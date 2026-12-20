/**
 * @Author: Danson zheng
 * @Date: 2026-12-20
 * @Description: 目录体积缓存 —— 缓存「目录 → (mtime, 总字节, 文件数)」，重复测量时若目录 mtime 未变直接复用，
 *               跳过递归遍历（DirectorySizer 被卸载/AI缓存/系统清理共用，重复扫描提速明显）。
 *               设计要点：
 *               1. 存储位置 ~/Library/Application Support/MacClean/VolumeCache/volume_cache.json（AppDirectories 新增）；
 *               2. 失效：目录 mtime 变化即失效（内容变更）；
 *               3. 容量限制：最多 maxEntries 条，超出按 cachedAt 淘汰最旧；24h 过期；损坏重建；
 *               4. 线程模型：并发测量中多线程读写，用 NSLock 保护；load/save 由 measureAll 在起止各调一次。
 */

import Foundation
import MacCleanCore
import os

/// 目录体积缓存
public final class VolumeCache: @unchecked Sendable {

    private struct Entry: Codable, Sendable {
        var mtime: Date
        var bytes: Int64
        var fileCount: Int
        var cachedAt: Date
    }

    /// 单文件最多缓存的目录数
    public static let maxEntries = 10000
    /// 单条缓存过期时间（秒，默认 24h）
    public static let maxAgeSeconds: TimeInterval = 24 * 60 * 60

    private let fileURL: URL
    private var entries: [String: Entry] = [:]
    private let lock = NSLock()

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let dir = AppDirectories.volumeCache
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("volume_cache.json")
        }
    }

    // MARK: - 持久化

    public func load() {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            entries = try JSONDecoder().decode([String: Entry].self, from: data)
            MacLog.scanner.infoPub("[体积缓存] 加载完成：\(entries.count) 条")
        } catch {
            MacLog.scanner.errorPub("[体积缓存] 加载失败，将重建：\(error.localizedDescription)")
            entries.removeAll()
        }
    }

    public func save() {
        lock.lock()
        evictIfNeededLocked()
        let snapshot = entries
        lock.unlock()
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
            MacLog.scanner.infoPub("[体积缓存] 写回完成：\(snapshot.count) 条")
        } catch {
            MacLog.scanner.errorPub("[体积缓存] 写回失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 查询 / 存储

    /// 查询缓存：目录 mtime 未变且未过期 -> 返回 (总字节, 文件数)；否则 nil
    public func total(for url: URL, currentMtime: Date) -> (bytes: Int64, fileCount: Int)? {
        lock.lock()
        defer { lock.unlock() }
        let key = url.standardizedFileURL.path(percentEncoded: false)
        guard let entry = entries[key] else { return nil }
        guard abs(entry.mtime.timeIntervalSince(currentMtime)) < 1.0 else { return nil }
        guard Date().timeIntervalSince(entry.cachedAt) < Self.maxAgeSeconds else { return nil }
        return (entry.bytes, entry.fileCount)
    }

    /// 存储一条目录体积
    public func store(url: URL, mtime: Date, bytes: Int64, fileCount: Int) {
        lock.lock()
        defer { lock.unlock() }
        let key = url.standardizedFileURL.path(percentEncoded: false)
        entries[key] = Entry(mtime: mtime, bytes: bytes, fileCount: fileCount, cachedAt: Date())
    }

    /// 当前条目数（诊断用）
    public var entryCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    /// 清空（内存 + 磁盘）
    public func clear() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
        try? FileManager.default.removeItem(at: fileURL)
    }

    // MARK: - 容量淘汰

    private func evictIfNeededLocked() {
        let now = Date()
        for (key, entry) in entries where now.timeIntervalSince(entry.cachedAt) >= Self.maxAgeSeconds {
            entries.removeValue(forKey: key)
        }
        guard entries.count > Self.maxEntries else { return }
        let keysByAge = entries.sorted { $0.value.cachedAt < $1.value.cachedAt }.map { $0.key }
        for key in keysByAge where entries.count > Self.maxEntries {
            entries.removeValue(forKey: key)
        }
    }
}

/// 进程级共享体积缓存（跨多次测量复用）
public enum SharedVolumeCache {
    public static let shared = VolumeCache()
}
