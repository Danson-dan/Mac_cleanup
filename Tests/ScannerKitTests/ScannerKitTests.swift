/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 扫描引擎单元测试（Swift Testing）—— 文件发现、大小过滤、目录输出、进度事件、取消。
 */

import Foundation
import Testing
@testable import MacCleanCore
@testable import ScannerKit

@Suite("目录扫描器")
struct DirectoryScannerTests {

    /// 构建临时沙箱
    private func makeSandbox() -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("macclean-scanner-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// 基础扫描：找到全部常规文件
    @Test("全量文件发现")
    func scanFindsAllFiles() async throws {
        let root = makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }
        try "aaaa".write(to: root.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let sub = root.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try "bb".write(to: sub.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)

        let scanner = DirectoryScanner(root: root)
        var found: [FileRecord] = []
        var summary: ScanSummary?

        for await event in scanner.scan() {
            switch event {
            case .found(let record): found.append(record)
            case .finished(let s): summary = s
            case .progress: break
            }
        }

        #expect(Set(found.map { $0.path.lastPathComponent }) == Set(["a.txt", "b.txt"]))
        let totalBytes = found.reduce(0) { $0 + $1.sizeBytes }
        #expect(totalBytes == 6, "4 + 2 字节")
        #expect(summary?.pathsScanned == 3, "根 + 子目录 + 两个文件 = 遍历 3 项")
    }

    /// minFileSize 过滤：小于阈值的文件不产出
    @Test("大小阈值过滤")
    func minFileSizeFilter() async throws {
        let root = makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }
        try String(repeating: "x", count: 1000).write(to: root.appendingPathComponent("big.txt"), atomically: true, encoding: .utf8)
        try "tiny".write(to: root.appendingPathComponent("tiny.txt"), atomically: true, encoding: .utf8)

        let scanner = DirectoryScanner(root: root, minFileSize: 100)
        var found: [FileRecord] = []
        for await event in scanner.scan() {
            if case .found(let record) = event { found.append(record) }
        }
        #expect(found.map { $0.path.lastPathComponent } == ["big.txt"])
    }

    /// includeDirectories 开启时目录也产出
    @Test("目录输出开关")
    func includeDirectories() async throws {
        let root = makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("folder"), withIntermediateDirectories: true)
        try "x".write(to: root.appendingPathComponent("folder/f.txt"), atomically: true, encoding: .utf8)

        let scanner = DirectoryScanner(root: root, includeDirectories: true)
        var dirs = 0
        var files = 0
        for await event in scanner.scan() {
            if case .found(let record) = event {
                if record.isRegularFile { files += 1 } else { dirs += 1 }
            }
        }
        #expect(dirs == 1)
        #expect(files == 1)
    }

    // 说明：旧测试「保护区根拒绝」已删除。它断言扫描器拒绝保护区根目录（如 /System），
    // 但 a3d2e54 有意移除了该逻辑——主目录本身是合法扫描根，扫描器不做保护区拒绝（只读元数据无害），
    // 保护区硬约束下沉到删除层 ProtectedPaths.protectionReason（由 MacCleanCoreTests/ProtectedPathsTests 覆盖）。
    // 若在此恢复拒绝逻辑，会导致主目录扫描秒回 0 结果（大文件/重复/图片/空间分析全部失效）。

    /// 进度心跳事件会出现
    @Test("进度心跳")
    func progressEvents() async throws {
        let root = makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }
        for index in 0..<20 {
            try "\(index)".write(to: root.appendingPathComponent("f\(index).txt"), atomically: true, encoding: .utf8)
        }
        let scanner = DirectoryScanner(root: root, progressInterval: 5)
        var progressCount = 0
        for await event in scanner.scan() {
            if case .progress = event { progressCount += 1 }
        }
        #expect(progressCount > 0, "应产生至少一次进度心跳")
    }
}

@Suite("目录大小测量")
struct DirectorySizerTests {

    /// 测量目录：累加所有常规文件
    @Test("目录测量")
    func measureDirectory() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("macclean-sizer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try String(repeating: "a", count: 300).write(to: root.appendingPathComponent("1.txt"), atomically: true, encoding: .utf8)
        try String(repeating: "b", count: 200).write(to: root.appendingPathComponent("2.txt"), atomically: true, encoding: .utf8)

        let (bytes, count) = DirectorySizer.measure(root)
        #expect(bytes == 500)
        #expect(count == 2)
    }

    /// 并发测量多个目录
    @Test("并发测量")
    func measureAll() async throws {
        let rootA = FileManager.default.temporaryDirectory.appendingPathComponent("macclean-sizer-a-\(UUID().uuidString)")
        let rootB = FileManager.default.temporaryDirectory.appendingPathComponent("macclean-sizer-b-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: rootA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: rootB, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: rootA)
            try? FileManager.default.removeItem(at: rootB)
        }
        try "aaa".write(to: rootA.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "bb".write(to: rootB.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)

        let results = await DirectorySizer.measureAll([rootA, rootB], maxConcurrency: 4)
        #expect(results[rootA] == 3)
        #expect(results[rootB] == 2)
    }
}

@Suite("扫描索引缓存")
struct ScanIndexCacheTests {

    /// 临时缓存文件路径（每个用例独立）
    private func makeCacheFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("macclean-scanindex-\(UUID().uuidString).json")
    }

    /// 存入后按相同 mtime 查询 -> 命中并返回子项
    @Test("存取命中")
    func roundTripHit() {
        let file = makeCacheFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let cache = ScanIndexCache(fileURL: file)
        let dir = URL(fileURLWithPath: "/tmp/fake-dir")
        let mtime = Date()
        let children = [
            CachedChild(path: "/tmp/fake-dir/a.txt", mtime: mtime, size: 100, isDirectory: false),
            CachedChild(path: "/tmp/fake-dir/sub", mtime: mtime, size: 0, isDirectory: true)
        ]
        cache.store(directory: dir, mtime: mtime, children: children)

        let hit = cache.childEntries(of: dir, currentMtime: mtime)
        #expect(hit != nil)
        #expect(hit?.count == 2)
    }

    /// 目录 mtime 变化 -> 失效返回 nil（触发重扫）
    @Test("mtime 变化失效")
    func mtimeMismatchInvalidates() {
        let file = makeCacheFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let cache = ScanIndexCache(fileURL: file)
        let dir = URL(fileURLWithPath: "/tmp/fake-dir-2")
        cache.store(directory: dir, mtime: Date(), children: [
            CachedChild(path: "/tmp/fake-dir-2/a.txt", mtime: Date(), size: 1, isDirectory: false)
        ])

        // 用明显不同的 mtime 查询（+10 秒）
        let changed = cache.childEntries(of: dir, currentMtime: Date().addingTimeInterval(10))
        #expect(changed == nil)
    }

    /// save 后用新实例 load -> 跨实例持久化命中（验证 JSON 落盘）
    @Test("持久化跨实例命中")
    func persistsAcrossInstances() {
        let file = makeCacheFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let dir = URL(fileURLWithPath: "/tmp/fake-dir-3")
        let mtime = Date()

        let writer = ScanIndexCache(fileURL: file)
        writer.store(directory: dir, mtime: mtime, children: [
            CachedChild(path: "/tmp/fake-dir-3/a.txt", mtime: mtime, size: 42, isDirectory: false)
        ])
        writer.save()

        let reader = ScanIndexCache(fileURL: file)
        reader.load()
        let hit = reader.childEntries(of: dir, currentMtime: mtime)
        #expect(hit != nil)
        #expect(hit?.first?.size == 42)
    }

    /// 超过目录数上限 -> 淘汰最旧（容量限制生效）
    @Test("容量淘汰最旧")
    func capacityEviction() {
        let file = makeCacheFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let cache = ScanIndexCache(fileURL: file)

        // 存入上限 + 5 个目录，前几个 cachedAt 更早
        let limit = ScanIndexCache.maxDirectories
        for index in 0..<(limit + 5) {
            let dir = URL(fileURLWithPath: "/tmp/cap-dir-\(index)")
            // 通过连续 store 自然产生递增 cachedAt；index 越大越新
            cache.store(directory: dir, mtime: Date(), children: [
                CachedChild(path: "/tmp/cap-dir-\(index)/f", mtime: Date(), size: 1, isDirectory: false)
            ])
        }
        cache.save()

        // 重新加载后目录数应回落到上限内
        let reloaded = ScanIndexCache(fileURL: file)
        reloaded.load()
        #expect(reloaded.directoryCount <= limit)
    }

    /// 缓存短路端到端：缓存里放一个磁盘上不存在的"幽灵文件"，
    /// 带缓存扫描时应产出它——只有走了缓存短路（不读磁盘）才可能发生。
    @Test("缓存短路产出幽灵文件")
    func cacheShortCircuitYieldsGhostFile() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("macclean-ghost-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        // 磁盘上只有一个真实文件
        try "real".write(to: root.appendingPathComponent("real.txt"), atomically: true, encoding: .utf8)

        // 取根目录真实 mtime，按它写入缓存（含一个磁盘上不存在的 ghost.txt）
        let rootMtime = try root.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate!
        let cacheFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("macclean-ghost-idx-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: cacheFile) }
        let cache = ScanIndexCache(fileURL: cacheFile)
        cache.store(directory: root, mtime: rootMtime, children: [
            CachedChild(path: root.appendingPathComponent("real.txt").path, mtime: rootMtime, size: 4, isDirectory: false),
            CachedChild(path: root.appendingPathComponent("ghost.txt").path, mtime: rootMtime, size: 999, isDirectory: false)
        ])
        // 必须先持久化：扫描器 run() 开头会 load() 从磁盘重载，未落盘的内存条目会被清空
        cache.save()

        // 带缓存扫描：应产出 real.txt（磁盘）+ ghost.txt（仅缓存）
        let scanner = DirectoryScanner(root: root, indexCache: cache)
        var names: Set<String> = []
        for await event in scanner.scan() {
            if case .found(let record) = event {
                names.insert(record.path.lastPathComponent)
            }
        }
        #expect(names.contains("real.txt"))
        #expect(names.contains("ghost.txt"), "ghost.txt 磁盘上不存在，只有缓存短路才会产出")
    }
}

@Suite("目录体积缓存")
struct VolumeCacheTests {

    private func makeCacheFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("macclean-volcache-\(UUID().uuidString).json")
    }

    /// 存取命中：mtime 匹配时返回缓存体积
    @Test("存取命中")
    func roundTripHit() {
        let file = makeCacheFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let cache = VolumeCache(fileURL: file)
        let dir = URL(fileURLWithPath: "/tmp/fake-vol-dir")
        let mtime = Date()
        cache.store(url: dir, mtime: mtime, bytes: 1234, fileCount: 5)
        let hit = cache.total(for: dir, currentMtime: mtime)
        #expect(hit?.bytes == 1234)
        #expect(hit?.fileCount == 5)
    }

    /// mtime 变化 -> 失效
    @Test("mtime 变化失效")
    func invalidatesOnMtimeChange() {
        let file = makeCacheFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let cache = VolumeCache(fileURL: file)
        let dir = URL(fileURLWithPath: "/tmp/fake-vol-dir-2")
        let mtime = Date()
        cache.store(url: dir, mtime: mtime, bytes: 100, fileCount: 1)
        #expect(cache.total(for: dir, currentMtime: mtime.addingTimeInterval(10)) == nil)
    }

    /// 持久化：save 后新实例 load 仍能命中
    @Test("持久化跨实例命中")
    func persistsAcrossInstances() {
        let file = makeCacheFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let dir = URL(fileURLWithPath: "/tmp/fake-vol-dir-3")
        let mtime = Date()
        let writer = VolumeCache(fileURL: file)
        writer.store(url: dir, mtime: mtime, bytes: 999, fileCount: 3)
        writer.save()

        let reader = VolumeCache(fileURL: file)
        reader.load()
        #expect(reader.total(for: dir, currentMtime: mtime)?.bytes == 999)
    }
}
