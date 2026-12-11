/**
 * @Author: Danson zheng
 * @Date: 2026-12-11
 * @Description: 扫描结果索引缓存 —— 解决"每次重复全盘扫描很慢"：
 *               把每个目录的直接子项清单（路径/mtime/size/类型）按目录绝对路径缓存到单个 JSON 文件。
 *               下次扫描时若目录 mtime 未变，DirectoryScanner 直接复用缓存的子项（静止子树 O(1) 短路），
 *               只对 mtime 变化的目录重新枚举。
 *               设计要点：
 *               1. 存储位置 ~/Library/Application Support/MacClean/ScanIndex/scan_index.json（AppDirectories.scanIndex）；
 *               2. 容量限制：最多 maxDirectories 个目录 / maxTotalEntries 条子项，超出按 cachedAt 淘汰最旧；
 *               3. 过期：单条超过 maxAgeSeconds（默认 24h）视为失效；JSON 损坏则整体重建（返回空表）；
 *               4. 线程模型：由 DirectoryScanner 在单次扫描任务内串行调用 load/store，非线程安全（调用方保证）。
 */

import Foundation
import MacCleanCore
import os

/// 缓存的目录条目：目录 mtime + 直接子项清单
public struct CachedDirectory: Codable, Sendable {
    /// 目录绝对路径（同时作为字典键，冗余存储便于淘汰时定位）
    public var path: String
    /// 扫描时该目录的 mtime（用于短路命中判断）
    public var mtime: Date
    /// 直接子项（常规文件 + 子目录）
    public var children: [CachedChild]
    /// 写入时间（用于容量淘汰与过期）
    public var cachedAt: Date

    public init(path: String, mtime: Date, children: [CachedChild], cachedAt: Date) {
        self.path = path
        self.mtime = mtime
        self.children = children
        self.cachedAt = cachedAt
    }
}

/// 缓存的直接子项（常规文件或子目录）
public struct CachedChild: Codable, Sendable {
    public let path: String
    public let mtime: Date?
    public let size: Int64
    public let isDirectory: Bool

    public init(path: String, mtime: Date?, size: Int64, isDirectory: Bool) {
        self.path = path
        self.mtime = mtime
        self.size = size
        self.isDirectory = isDirectory
    }
}

/// 扫描结果索引缓存
public final class ScanIndexCache: @unchecked Sendable {

    /// 单文件最多缓存的目录数（超出淘汰最旧）
    public static let maxDirectories = 2000
    /// 单文件最多缓存的子项总数（超出淘汰最旧）
    public static let maxTotalEntries = 20000
    /// 单条缓存过期时间（秒，默认 24h）
    public static let maxAgeSeconds: TimeInterval = 24 * 60 * 60

    /// 缓存文件路径
    private let fileURL: URL
    /// 目录路径 -> 缓存条目（内部字典）
    private var directories: [String: CachedDirectory] = [:]
    private let lock = NSLock()

    public init(fileURL: URL? = nil) {
        // 默认存到 AppDirectories.scanIndex/scan_index.json；测试可注入临时路径
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let dir = AppDirectories.scanIndex
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("scan_index.json")
        }
    }

    // MARK: - 持久化

    /// 从磁盘加载缓存（损坏/缺失则返回空表，不影响扫描）
    public func load() {
        lock.lock()
        defer { lock.unlock() }
        directories.removeAll()
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let list = try JSONDecoder().decode([CachedDirectory].self, from: data)
            for entry in list {
                directories[entry.path] = entry
            }
            MacLog.scanner.infoPub("[索引缓存] 加载完成：\(directories.count) 个目录")
        } catch {
            // 边界：JSON 损坏 -> 整体重建（丢弃旧缓存）
            MacLog.scanner.errorPub("[索引缓存] 加载失败，将重建：\(error.localizedDescription)")
            directories.removeAll()
        }
    }

    /// 写回磁盘（容量淘汰 + 原子写入）
    public func save() {
        lock.lock()
        evictIfNeededLocked()
        let snapshot = Array(directories.values)
        lock.unlock()

        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
            MacLog.scanner.infoPub("[索引缓存] 写回完成：\(snapshot.count) 个目录 -> \(fileURL.path)")
        } catch {
            MacLog.scanner.errorPub("[索引缓存] 写回失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 查询 / 存储

    /// 查询目录子项：目录 mtime 未变且未过期 -> 返回缓存的子项（短路）；否则 nil（需重扫）
    public func childEntries(of directory: URL, currentMtime: Date) -> [CachedChild]? {
        lock.lock()
        defer { lock.unlock() }
        let key = directory.standardizedFileURL.path(percentEncoded: false)
        guard let entry = directories[key] else { return nil }
        // mtime 未变（1 秒容差，兼容文件系统时间戳精度）
        guard abs(entry.mtime.timeIntervalSince(currentMtime)) < 1.0 else { return nil }
        // 未过期
        guard Date().timeIntervalSince(entry.cachedAt) < Self.maxAgeSeconds else { return nil }
        return entry.children
    }

    /// 存储一个目录的直接子项清单
    public func store(directory: URL, mtime: Date, children: [CachedChild]) {
        lock.lock()
        defer { lock.unlock() }
        let key = directory.standardizedFileURL.path(percentEncoded: false)
        directories[key] = CachedDirectory(
            path: key,
            mtime: mtime,
            children: children,
            cachedAt: Date()
        )
    }

    /// 清空缓存（内存 + 磁盘）
    public func clear() {
        lock.lock()
        directories.removeAll()
        lock.unlock()
        try? FileManager.default.removeItem(at: fileURL)
        MacLog.scanner.infoPub("[索引缓存] 已清空")
    }

    /// 当前缓存的目录数（诊断用）
    public var directoryCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return directories.count
    }

    // MARK: - 容量淘汰

    /// 超出目录数或子项总数上限时，按 cachedAt 从旧到新淘汰（调用方需已持锁）
    private func evictIfNeededLocked() {
        // 先淘汰过期条目
        let now = Date()
        for (key, entry) in directories where now.timeIntervalSince(entry.cachedAt) >= Self.maxAgeSeconds {
            directories.removeValue(forKey: key)
        }

        // 子项总数或目录数超限 -> 按 cachedAt 旧->新淘汰整目录，直到回到上限内
        func totalEntries() -> Int {
            directories.values.reduce(0) { $0 + $1.children.count }
        }
        guard totalEntries() > Self.maxTotalEntries || directories.count > Self.maxDirectories else { return }
        let keysByAge = directories
            .sorted { $0.value.cachedAt < $1.value.cachedAt }
            .map { $0.key }
        for key in keysByAge {
            if totalEntries() <= Self.maxTotalEntries && directories.count <= Self.maxDirectories {
                break
            }
            directories.removeValue(forKey: key)
        }
    }
}
