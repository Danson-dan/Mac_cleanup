/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 目录扫描引擎 —— 元数据级遍历（FileManager.enumerator + URLResourceValues，不读文件内容）。
 *               设计决策：
 *               1. 单根目录用枚举器一次遍历（比 naive TaskGroup 递归更快更稳），
 *                  并行度在"多根并发"层面由上层（Service）控制；
 *               2. 输出 AsyncStream<ScanEvent>，支持实时进度与取消；
 *               3. 自动跳过系统保护区、符号链接循环、iCloud 占位（只标记不深入）。
 */

import Foundation
import os
import MacCleanCore

/// 目录扫描器
public final class DirectoryScanner: @unchecked Sendable {

    /// 扫描根目录
    private let root: URL
    /// 只输出大于该值的文件（大文件扫描用；nil 表示不过滤）
    private let minFileSize: Int64?
    /// 是否同时输出目录记录（false：只输出常规文件）
    private let includeDirectories: Bool
    /// 进度心跳间隔（每扫描 N 个路径发一次）
    private let progressInterval: Int

    /// 取消标记（线程安全）
    private let cancellationLock = NSLock()
    private var cancelled = false

    public init(
        root: URL,
        minFileSize: Int64? = nil,
        includeDirectories: Bool = false,
        progressInterval: Int = 500
    ) {
        self.root = root
        self.minFileSize = minFileSize
        self.includeDirectories = includeDirectories
        self.progressInterval = progressInterval
    }

    /// 请求取消扫描（协作式，下一轮循环生效）
    public func cancel() {
        cancellationLock.lock()
        cancelled = true
        cancellationLock.unlock()
        MacLog.scanner.infoPub("[扫描引擎] 收到取消请求：\(root.path)")
    }

    private var isCancelled: Bool {
        cancellationLock.lock()
        defer { cancellationLock.unlock() }
        return cancelled
    }

    /// 执行扫描，返回事件流（流结束时自动完成）
    public func scan() -> AsyncStream<ScanEvent> {
        AsyncStream { continuation in
            let task = Task(priority: .utility) {
                await self.run(continuation: continuation)
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// 扫描主逻辑（事件流内部任务）
    private func run(continuation: AsyncStream<ScanEvent>.Continuation) async {
        let startTime = Date()
        let fm = FileManager.default
        MacLog.scanner.infoPub("[扫描引擎] 开始扫描：\(root.path)")

        // 边界情况 1：根目录不存在
        guard fm.fileExists(atPath: root.path) else {
            MacLog.scanner.infoPub("[扫描引擎] 根目录不存在，直接结束：\(root.path)")
            continuation.yield(.finished(ScanSummary(pathsScanned: 0, bytesSeen: 0, errorCount: 0, elapsedSeconds: 0)))
            continuation.finish()
            return
        }

        // 边界情况 2：根目录本身命中保护区，直接拒绝
        if let reason = ProtectedPaths.protectionReason(for: root) {
            MacLog.scanner.errorPub("[扫描引擎] 拒绝扫描保护区路径：\(root.path)，原因：\(reason)")
            continuation.yield(.finished(ScanSummary(pathsScanned: 0, bytesSeen: 0, errorCount: 0, elapsedSeconds: 0)))
            continuation.finish()
            return
        }

        let keys: [URLResourceKey] = [
            .isRegularFileKey, .isDirectoryKey, .fileSizeKey,
            .contentModificationDateKey, .isSymbolicLinkKey,
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey
        ]
        let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { url, error in
                // 边界情况 3：单目录读失败（权限等），记录并继续扫其他目录
                MacLog.scanner.debugPub("[扫描引擎] 目录读取失败，跳过：\(url.path)，错误：\(error.localizedDescription)")
                return true
            }
        )

        var pathsScanned = 0
        var bytesSeen: Int64 = 0
        var errorCount = 0
        var sinceLastProgress = 0

        while let element = enumerator?.nextObject() as? URL {
            // 协作式取消 + 用户主动取消
            if Task.isCancelled || isCancelled {
                MacLog.scanner.infoPub("[扫描引擎] 扫描被取消：\(root.path)")
                break
            }

            pathsScanned += 1
            sinceLastProgress += 1

            let values = try? element.resourceValues(forKeys: Set(keys))
            guard let values else {
                errorCount += 1
                continue
            }

            // 跳过符号链接（防循环、防误报）
            if values.isSymbolicLink == true { continue }

            let isRegular = values.isRegularFile ?? false
            let isDir = values.isDirectory ?? false

            // iCloud 占位：只记录标记，大小按 0 计（内容不在本机）
            let isICloudItem = values.isUbiquitousItem ?? false
            var isPlaceholder = false
            if let status = values.ubiquitousItemDownloadingStatus, isICloudItem {
                isPlaceholder = status != .current
            }

            if isRegular {
                let size = isPlaceholder ? 0 : Int64(values.fileSize ?? 0)
                bytesSeen += size
                // 大文件过滤（minFileSize 模式）
                if let minSize = minFileSize, size < minSize {
                    if sinceLastProgress >= progressInterval {
                        sinceLastProgress = 0
                        continuation.yield(.progress(pathsScanned: pathsScanned, bytesSeen: bytesSeen, currentPath: element.path))
                    }
                    continue
                }
                continuation.yield(.found(FileRecord(
                    path: element,
                    sizeBytes: size,
                    isRegularFile: true,
                    modifiedAt: values.contentModificationDate,
                    isICloudPlaceholder: isPlaceholder
                )))
            } else if isDir && includeDirectories && !isPlaceholder {
                continuation.yield(.found(FileRecord(
                    path: element,
                    sizeBytes: 0,
                    isRegularFile: false,
                    modifiedAt: values.contentModificationDate,
                    isICloudPlaceholder: false
                )))
            }

            if sinceLastProgress >= progressInterval {
                sinceLastProgress = 0
                continuation.yield(.progress(pathsScanned: pathsScanned, bytesSeen: bytesSeen, currentPath: element.path))
            }
        }

        let elapsed = Date().timeIntervalSince(startTime)
        let summary = ScanSummary(pathsScanned: pathsScanned, bytesSeen: bytesSeen, errorCount: errorCount, elapsedSeconds: elapsed)
        MacLog.scanner.infoPub("[扫描引擎] 扫描完成：\(root.path)，遍历 \(pathsScanned) 项，\(ByteSize.humanReadable(bytesSeen))，错误 \(errorCount)，耗时 \(String(format: "%.2f", elapsed)) 秒")
        continuation.yield(.finished(summary))
        continuation.finish()
    }
}

/// 目录大小测量器（规则求值后补齐目录大小用）
public enum DirectorySizer {

    /// 测量单个路径大小（文件直接取属性；目录递归累加常规文件）
    /// - Returns: (字节数, 文件数)
    public static func measure(_ url: URL) -> (bytes: Int64, fileCount: Int) {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return (0, 0) }
        if !isDirectory.boolValue {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            return (Int64(values?.fileSize ?? 0), 1)
        }

        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: keys, options: [])
        var bytes: Int64 = 0
        var count = 0
        while let element = enumerator?.nextObject() as? URL {
            let values = try? element.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true {
                bytes += Int64(values?.fileSize ?? 0)
                count += 1
            }
        }
        return (bytes, count)
    }

    /// 并发测量多个目录（有限并发，避免 IO 风暴）
    /// - Parameter maxConcurrency: 最大并发数
    /// - Parameter onProgress: 每个目录开始测量时回调（UI 滚动显示当前路径）
    public static func measureAll(
        _ urls: [URL],
        maxConcurrency: Int = 8,
        onProgress: (@Sendable (URL) -> Void)? = nil
    ) async -> [URL: Int64] {
        var results: [URL: Int64] = [:]
        // 简单分批并发，保证顺序安全
        var batch: [URL] = []
        for url in urls {
            batch.append(url)
            if batch.count >= maxConcurrency {
                await measureBatch(batch, into: &results, onProgress: onProgress)
                batch.removeAll()
            }
        }
        if !batch.isEmpty {
            await measureBatch(batch, into: &results, onProgress: onProgress)
        }
        return results
    }

    private static func measureBatch(
        _ batch: [URL],
        into results: inout [URL: Int64],
        onProgress: (@Sendable (URL) -> Void)? = nil
    ) async {
        await withTaskGroup(of: (URL, Int64).self) { group in
            for url in batch {
                onProgress?(url)
                group.addTask {
                    MacLog.scanner.debugPub("[扫描引擎] 测量目录大小：\(url.path)")
                    let (bytes, _) = measure(url)
                    return (url, bytes)
                }
            }
            for await (url, bytes) in group {
                results[url] = bytes
            }
        }
    }
}
