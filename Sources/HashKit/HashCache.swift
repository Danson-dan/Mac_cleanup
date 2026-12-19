/**
 * @Author: Danson zheng
 * @Date: 2026-12-19
 * @Description: 文件哈希缓存 —— 对齐 Czkawka 的 use_prehash_cache：把「路径 → (mtime, size, hash)」持久化，
 *               重复扫描时若文件 mtime/size 未变，直接复用缓存的哈希，跳过读文件内容（IO 密集操作的免重算）。
 *               设计要点：
 *               1. 存储位置 ~/Library/Application Support/MacClean/HashCache/hash_cache.json（AppDirectories 新增目录）；
 *               2. 失效：mtime 或 size 变化即失效（文件被改/被替换）；
 *               3. 容量限制：最多 maxEntries 条，超出按 cachedAt 淘汰最旧；24h 过期；
 *               4. 线程模型：并发扫描中多线程读写，用 NSLock 保护；load/save 由调用方在扫描起止各调一次。
 */

import Foundation
import MacCleanCore
import os

/// 哈希缓存条目
private struct HashCacheEntry: Codable, Sendable {
    var mtime: Date
    var size: Int64
    var hash: String
    var cachedAt: Date
}

/// 文件哈希缓存
public final class HashCache: @unchecked Sendable {

    /// 单文件最多缓存的条目数
    public static let maxEntries = 20000
    /// 单条缓存过期时间（秒，默认 24h）
    public static let maxAgeSeconds: TimeInterval = 24 * 60 * 60

    private let fileURL: URL
    private var entries: [String: HashCacheEntry] = [:]
    private let lock = NSLock()

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let dir = AppDirectories.hashCache
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("hash_cache.json")
        }
    }

    // MARK: - 持久化

    /// 从磁盘加载（损坏/缺失则空表）
    public func load() {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let list = try JSONDecoder().decode([String: HashCacheEntry].self, from: data)
            entries = list
            MacLog.hash.infoPub("[哈希缓存] 加载完成：\(entries.count) 条")
        } catch {
            MacLog.hash.errorPub("[哈希缓存] 加载失败，将重建：\(error.localizedDescription)")
            entries.removeAll()
        }
    }

    /// 写回磁盘（容量淘汰 + 原子写）
    public func save() {
        lock.lock()
        evictIfNeededLocked()
        let snapshot = entries
        lock.unlock()
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
            MacLog.hash.infoPub("[哈希缓存] 写回完成：\(snapshot.count) 条")
        } catch {
            MacLog.hash.errorPub("[哈希缓存] 写回失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 查询 / 存储

    /// 查询缓存：路径 + mtime + size 均匹配且未过期 -> 返回缓存哈希；否则 nil
    public func hash(for path: URL, mtime: Date?, size: Int64) -> String? {
        guard let mtime else { return nil }
        lock.lock()
        defer { lock.unlock() }
        let key = path.standardizedFileURL.path(percentEncoded: false)
        guard let entry = entries[key] else { return nil }
        guard entry.size == size else { return nil }
        guard abs(entry.mtime.timeIntervalSince(mtime)) < 1.0 else { return nil }
        guard Date().timeIntervalSince(entry.cachedAt) < Self.maxAgeSeconds else { return nil }
        return entry.hash
    }

    /// 存储一条哈希
    public func store(path: URL, mtime: Date?, size: Int64, hash: String) {
        guard let mtime else { return }
        lock.lock()
        defer { lock.unlock() }
        let key = path.standardizedFileURL.path(percentEncoded: false)
        entries[key] = HashCacheEntry(mtime: mtime, size: size, hash: hash, cachedAt: Date())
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

/// 进程级共享哈希缓存（跨多次扫描复用）
public enum SharedHashCache {
    public static let shared = HashCache()
}
