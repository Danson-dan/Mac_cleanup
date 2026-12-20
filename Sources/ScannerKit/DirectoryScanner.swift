/**
 * @Author: Danson zheng
 * @Date: 2026-12-11
 * @Description: 目录扫描引擎 —— 元数据级遍历（URLResourceValues，不读文件内容）。
 *               设计决策：
 *               1. 逐目录递归（contentsOfDirectory + 递归子目录），便于按目录粒度做索引缓存短路：
 *                  目录 mtime 未变 -> 直接复用缓存的子项，静止子树 O(1)，只重扫变更子树；
 *               2. 缓存默认关闭（useCache: false），由上层扫描服务按需开启（传同一个 ScanIndexCache 实例跨多次扫描复用）；
 *               3. 输出 AsyncStream<ScanEvent>，支持实时进度与协作式取消；
 *               4. 自动跳过符号链接（防循环）、iCloud 占位只标记不深入（大小按 0 计）；
 *               5. 不做保护区拒绝（a3d2e54：主目录本身是合法扫描根，删除层才有硬保护）。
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
    /// 索引缓存（nil = 不用缓存；传实例则开启短路复用）
    private let indexCache: ScanIndexCache?

    /// 取消标记（线程安全）
    private let cancellationLock = NSLock()
    private var cancelled = false

    public init(
        root: URL,
        minFileSize: Int64? = nil,
        includeDirectories: Bool = false,
        progressInterval: Int = 500,
        indexCache: ScanIndexCache? = nil
    ) {
        self.root = root
        self.minFileSize = minFileSize
        self.includeDirectories = includeDirectories
        self.progressInterval = progressInterval
        self.indexCache = indexCache
    }

    /// 便捷构造：开启索引缓存的扫描器（共享进程级缓存实例）
    public convenience init(
        root: URL,
        minFileSize: Int64? = nil,
        includeDirectories: Bool = false,
        progressInterval: Int = 500,
        useCache: Bool
    ) {
        self.init(
            root: root,
            minFileSize: minFileSize,
            includeDirectories: includeDirectories,
            progressInterval: progressInterval,
            indexCache: useCache ? SharedScanIndexCache.shared : nil
        )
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
            let task = Task {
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
        MacLog.scanner.infoPub("[扫描引擎] 开始扫描：\(root.path)（缓存 \(indexCache != nil ? "开" : "关")）")

        // 扫描前加载索引缓存（供短路复用）
        indexCache?.load()

        var pathsScanned = 0
        var bytesSeen: Int64 = 0
        var errorCount = 0
        var sinceLastProgress = 0
        var cacheHits = 0

        // 边界情况 1：根路径不存在
        guard fm.fileExists(atPath: root.path) else {
            MacLog.scanner.infoPub("[扫描引擎] 根路径不存在，直接结束：\(root.path)")
            indexCache?.save()
            continuation.yield(.finished(ScanSummary(pathsScanned: 0, bytesSeen: 0, errorCount: 0, elapsedSeconds: 0)))
            continuation.finish()
            return
        }

        let keys: [URLResourceKey] = [
            .isRegularFileKey, .isDirectoryKey, .fileSizeKey,
            .contentModificationDateKey, .isSymbolicLinkKey,
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey
        ]

        // 根路径自身：目录则计数并递归；常规文件则直接产出（与旧枚举器行为一致）
        do {
            let rootValues = try root.resourceValues(forKeys: Set(keys))
            if rootValues.isDirectory == true {
                // 注意：旧枚举器不产出根目录本身，故根目录不计入 pathsScanned（仅递归其子项）
                let (_, _, _, hits) = walkDirectory(
                    root, viaCache: true, keys: keys,
                    &pathsScanned, &bytesSeen, &errorCount, &sinceLastProgress,
                    continuation: continuation
                )
                cacheHits += hits
            } else if rootValues.isRegularFile == true {
                pathsScanned += 1
                let size = Int64(rootValues.fileSize ?? 0)
                bytesSeen += size
                if minFileSize == nil || size >= (minFileSize ?? 0) {
                    continuation.yield(.found(FileRecord(
                        path: root,
                        sizeBytes: size,
                        isRegularFile: true,
                        modifiedAt: rootValues.contentModificationDate,
                        isICloudPlaceholder: false
                    )))
                }
            }
        } catch {
            errorCount += 1
            MacLog.scanner.debugPub("[扫描引擎] 根路径属性读取失败：\(root.path)，错误：\(error.localizedDescription)")
        }

        indexCache?.save()
        let elapsed = Date().timeIntervalSince(startTime)
        let summary = ScanSummary(pathsScanned: pathsScanned, bytesSeen: bytesSeen, errorCount: errorCount, elapsedSeconds: elapsed)
        MacLog.scanner.infoPub("[扫描引擎] 扫描完成：\(root.path)，遍历 \(pathsScanned) 项，\(ByteSize.humanReadable(bytesSeen))，错误 \(errorCount)，缓存命中 \(cacheHits) 目录，耗时 \(String(format: "%.2f", elapsed)) 秒")
        continuation.yield(.finished(summary))
        continuation.finish()
    }

    // MARK: - 逐目录递归

    /// 遍历单个目录：先查缓存（命中则短路），未命中则枚举并写缓存，再递归子目录。
    /// 累加器用 inout 在单次扫描任务内串行更新（无并发竞争）。
    private func walkDirectory(
        _ directory: URL,
        viaCache: Bool,
        keys: [URLResourceKey],
        _ pathsScanned: inout Int,
        _ bytesSeen: inout Int64,
        _ errorCount: inout Int,
        _ sinceLastProgress: inout Int,
        continuation: AsyncStream<ScanEvent>.Continuation
    ) -> (added: Int, bytes: Int64, errors: Int, hits: Int) {
        if isCancelled || Task.isCancelled {
            return (0, 0, 0, 0)
        }

        let fm = FileManager.default
        var localAdded = 0
        var localBytes: Int64 = 0
        var localErrors = 0
        var localHits = 0

        // 目录 mtime 只取一次（查缓存与写缓存共用），减少每目录系统调用；未开启缓存时不取
        let cache = indexCache
        let dirMtime: Date? = (cache != nil)
            ? (try? directory.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            : nil

        // 1) 缓存短路：目录 mtime 未变 -> 直接产出缓存子项，并对子目录递归（子目录可继续命中）
        if viaCache, let cache,
           let dirMtime,
           let cachedChildren = cache.childEntries(of: directory, currentMtime: dirMtime) {
            localHits += 1
            for child in cachedChildren {
                pathsScanned += 1
                sinceLastProgress += 1
                let childURL = URL(fileURLWithPath: child.path)
                if child.isDirectory {
                    // 子目录：按需产出目录记录，再递归（递归内部会再查缓存）
                    if includeDirectories {
                        continuation.yield(.found(FileRecord(
                            path: childURL, sizeBytes: 0, isRegularFile: false,
                            modifiedAt: child.mtime, isICloudPlaceholder: false
                        )))
                        localAdded += 1
                    }
                    let sub = walkDirectory(childURL, viaCache: true, keys: keys,
                                                  &pathsScanned, &bytesSeen, &errorCount, &sinceLastProgress,
                                                  continuation: continuation)
                    localAdded += sub.added
                    localBytes += sub.bytes
                    localErrors += sub.errors
                    localHits += sub.hits
                } else {
                    // 常规文件：按 minFileSize 过滤后产出
                    if minFileSize == nil || child.size >= (minFileSize ?? 0) {
                        continuation.yield(.found(FileRecord(
                            path: childURL, sizeBytes: child.size, isRegularFile: true,
                            modifiedAt: child.mtime, isICloudPlaceholder: false
                        )))
                        localAdded += 1
                        localBytes += child.size
                    } else {
                        bytesSeen += child.size // 过滤掉也算"见过"的字节
                    }
                }
                if sinceLastProgress >= progressInterval {
                    sinceLastProgress = 0
                    continuation.yield(.progress(pathsScanned: pathsScanned, bytesSeen: bytesSeen, currentPath: child.path))
                }
            }
            return (localAdded, localBytes, localErrors, localHits)
        }

        // 2) 缓存未命中：枚举该目录直接子项
        let entries: [URL]
        do {
            entries = try fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: keys,
                options: []
            )
        } catch {
            // 边界：单目录读取失败（权限等），记录并继续
            errorCount += 1
            localErrors += 1
            MacLog.scanner.debugPub("[扫描引擎] 目录读取失败，跳过：\(directory.path)，错误：\(error.localizedDescription)")
            return (localAdded, localBytes, localErrors, localHits)
        }

        // 收集本轮子项写缓存
        var cachedChildren: [CachedChild] = []

        for element in entries {
            if isCancelled || Task.isCancelled { break }

            pathsScanned += 1
            sinceLastProgress += 1

            let values = try? element.resourceValues(forKeys: Set(keys))
            guard let values else {
                errorCount += 1
                localErrors += 1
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
            let mtime = values.contentModificationDate

            if isRegular {
                let size = isPlaceholder ? 0 : Int64(values.fileSize ?? 0)
                bytesSeen += size
                localBytes += size
                cachedChildren.append(CachedChild(path: element.path, mtime: mtime, size: size, isDirectory: false))
                // 大文件过滤（minFileSize 模式）
                if minFileSize == nil || size >= (minFileSize ?? 0) {
                    continuation.yield(.found(FileRecord(
                        path: element, sizeBytes: size, isRegularFile: true,
                        modifiedAt: mtime, isICloudPlaceholder: isPlaceholder
                    )))
                    localAdded += 1
                }
            } else if isDir {
                cachedChildren.append(CachedChild(path: element.path, mtime: mtime, size: 0, isDirectory: true))
                if includeDirectories && !isPlaceholder {
                    continuation.yield(.found(FileRecord(
                        path: element, sizeBytes: 0, isRegularFile: false,
                        modifiedAt: mtime, isICloudPlaceholder: false
                    )))
                    localAdded += 1
                }
                // 子目录递归（占位目录不深入）
                if !isPlaceholder {
                    let sub = walkDirectory(element, viaCache: true, keys: keys,
                                                  &pathsScanned, &bytesSeen, &errorCount, &sinceLastProgress,
                                                  continuation: continuation)
                    localAdded += sub.added
                    localBytes += sub.bytes
                    localErrors += sub.errors
                    localHits += sub.hits
                }
            }

            if sinceLastProgress >= progressInterval {
                sinceLastProgress = 0
                continuation.yield(.progress(pathsScanned: pathsScanned, bytesSeen: bytesSeen, currentPath: element.path))
            }
        }

        // 3) 写缓存：该目录 mtime + 直接子项清单（dirMtime 已在函数顶部取过，复用）
        if !isCancelled, let cache, let dirMtime {
            cache.store(directory: directory, mtime: dirMtime, children: cachedChildren)
        }

        return (localAdded, localBytes, localErrors, localHits)
    }
}

/// 进程级共享索引缓存（多次扫描跨调用复用；单 JSON 文件）
public enum SharedScanIndexCache {
    public static let shared = ScanIndexCache()
}

/// 目录大小测量器（规则求值后补齐目录大小用）
public enum DirectorySizer {

    /// 测量单个路径大小（文件直接取属性；目录递归累加常规文件）
    /// - Returns: (字节数, 文件数)
    public static func measure(_ url: URL) -> (bytes: Int64, fileCount: Int) {
        measure(url, cache: SharedVolumeCache.shared)
    }

    /// 测量单个路径大小（带体积缓存：目录 mtime 未变直接复用总大小，跳过递归遍历）
    static func measure(_ url: URL, cache: VolumeCache?) -> (bytes: Int64, fileCount: Int) {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return (0, 0) }
        if !isDirectory.boolValue {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            return (Int64(values?.fileSize ?? 0), 1)
        }

        // 体积缓存短路：目录 mtime 未变 -> 直接复用（静止目录 O(1)）
        let dirMtime = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if let cache, let dirMtime, let cached = cache.total(for: url, currentMtime: dirMtime) {
            return cached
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
        // 写体积缓存
        if let cache, let dirMtime {
            cache.store(url: url, mtime: dirMtime, bytes: bytes, fileCount: count)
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
        // 加载体积缓存（重复测量复用），结束写回
        SharedVolumeCache.shared.load()
        defer { SharedVolumeCache.shared.save() }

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
