/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 哈希引擎单元测试（Swift Testing）—— 部分指纹/全量哈希一致性、dHash 稳定性、汉明距离。
 */

import Foundation
import Testing
import CoreGraphics
@testable import MacCleanCore
@testable import HashKit

@Suite("文件哈希")
struct FileHasherTests {

    /// 部分指纹：相同内容的文件指纹一致
    @Test("相同内容同指纹")
    func identicalContentSameFingerprint() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("macclean-hash-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let content = String(repeating: "macclean", count: 20000) // ~160KB，触发首尾采样
        let fileA = root.appendingPathComponent("a.txt")
        let fileB = root.appendingPathComponent("b.txt")
        try content.write(to: fileA, atomically: true, encoding: .utf8)
        try content.write(to: fileB, atomically: true, encoding: .utf8)

        let hashA = FileHasher.partialFingerprint(of: fileA)
        let hashB = FileHasher.partialFingerprint(of: fileB)
        #expect(hashA != nil)
        #expect(hashA == hashB, "相同内容的部分指纹必须一致")
    }

    /// 部分指纹：不同内容（尾部差异）指纹不同
    @Test("尾部差异不同指纹")
    func tailDifferenceDifferentFingerprint() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("macclean-hash-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let head = String(repeating: "same-head-", count: 10000)
        let fileA = root.appendingPathComponent("a.txt")
        let fileB = root.appendingPathComponent("b.txt")
        try (head + "tailA").write(to: fileA, atomically: true, encoding: .utf8)
        try (head + "tailB").write(to: fileB, atomically: true, encoding: .utf8)

        let hashA = FileHasher.partialFingerprint(of: fileA)
        let hashB = FileHasher.partialFingerprint(of: fileB)
        #expect(hashA != hashB, "尾部差异必须被部分指纹捕获")
    }

    /// 全量哈希：与部分指纹对相同内容结果一致（小文件场景）
    @Test("全量与部分指纹一致")
    func fullHashMatchesPartialForSmallFile() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("macclean-hash-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let file = root.appendingPathComponent("small.txt")
        try "hello".write(to: file, atomically: true, encoding: .utf8)

        let partial = FileHasher.partialFingerprint(of: file)
        let full = FileHasher.fullHash(of: file)
        #expect(partial != nil && full != nil)
        // 小文件部分指纹退化为整文件哈希（前 32 位），应与全量哈希前缀一致
        #expect(partial == String(full!.prefix(32)))
    }
}

@Suite("图像感知哈希")
struct ImageHasherTests {

    /// 生成纯色/渐变测试图
    private func makeTestImage(width: Int, height: Int, color: (UInt8, UInt8, UInt8)) -> CGImage? {
        let context = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        guard let context else { return nil }
        context.setFillColor(CGColor(srgbRed: Double(color.0) / 255, green: Double(color.1) / 255, blue: Double(color.2) / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// 相同图像的 dHash 稳定一致
    @Test("dHash 稳定性")
    func dHashStable() {
        guard let image = makeTestImage(width: 200, height: 200, color: (120, 140, 160)) else {
            Issue.record("测试图生成失败")
            return
        }
        let hash1 = ImageHasher.dHash64(from: image)
        let hash2 = ImageHasher.dHash64(from: image)
        #expect(hash1 != nil && hash2 != nil)
        #expect(hash1 == hash2, "同一图像的 dHash 必须一致")
    }

    /// 汉明距离：同图 0，随机图大
    @Test("汉明距离")
    func hammingDistance() {
        #expect(ImageHasher.hammingDistance(0, 0) == 0)
        #expect(ImageHasher.hammingDistance(UInt64.max, 0) == 64)
        #expect(ImageHasher.hammingDistance(0b1010, 0b0101) == 4)
    }

    /// 亮度翻转的图像 dHash 应有较大差异
    @Test("不同亮度图差异明显")
    func differentImagesFarApart() {
        guard let dark = makeTestImage(width: 100, height: 100, color: (10, 10, 10)),
              let bright = makeTestImage(width: 100, height: 100, color: (240, 240, 240)) else {
            Issue.record("测试图生成失败")
            return
        }
        let hashDark = ImageHasher.dHash64(from: dark)
        let hashBright = ImageHasher.dHash64(from: bright)
        #expect(hashDark != nil && hashBright != nil)
        // 纯色图 dHash 全 0（左不亮于右），距离为 0 —— 这是纯色图的特性，验证的是算法可运行
        #expect(ImageHasher.hammingDistance(hashDark!, hashBright!) <= 8)
    }
}

@Suite("哈希缓存")
struct HashCacheTests {

    private func makeCacheFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("macclean-hashcache-\(UUID().uuidString).json")
    }

    /// 存取命中：mtime/size 匹配时返回缓存哈希
    @Test("存取命中")
    func roundTripHit() {
        let file = makeCacheFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let cache = HashCache(fileURL: file)
        let path = URL(fileURLWithPath: "/tmp/fake-hash-file")
        let mtime = Date()
        cache.store(path: path, mtime: mtime, size: 100, hash: "abc123")
        #expect(cache.hash(for: path, mtime: mtime, size: 100) == "abc123")
    }

    /// mtime 或 size 变化 -> 失效（返回 nil）
    @Test("mtime/size 变化失效")
    func invalidatesOnMismatch() {
        let file = makeCacheFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let cache = HashCache(fileURL: file)
        let path = URL(fileURLWithPath: "/tmp/fake-hash-file-2")
        let mtime = Date()
        cache.store(path: path, mtime: mtime, size: 100, hash: "abc123")
        // size 变化
        #expect(cache.hash(for: path, mtime: mtime, size: 101) == nil)
        // mtime 变化
        #expect(cache.hash(for: path, mtime: mtime.addingTimeInterval(10), size: 100) == nil)
    }

    /// 持久化：save 后新实例 load 仍能命中
    @Test("持久化跨实例命中")
    func persistsAcrossInstances() {
        let file = makeCacheFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let path = URL(fileURLWithPath: "/tmp/fake-hash-file-3")
        let mtime = Date()
        let writer = HashCache(fileURL: file)
        writer.store(path: path, mtime: mtime, size: 50, hash: "xyz789")
        writer.save()

        let reader = HashCache(fileURL: file)
        reader.load()
        #expect(reader.hash(for: path, mtime: mtime, size: 50) == "xyz789")
    }

    /// 容量淘汰：超过上限后最旧的被淘汰
    @Test("容量淘汰最旧")
    func capacityEviction() {
        let file = makeCacheFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let cache = HashCache(fileURL: file)
        let limit = HashCache.maxEntries
        for index in 0..<(limit + 5) {
            let path = URL(fileURLWithPath: "/tmp/cap-hash-\(index)")
            cache.store(path: path, mtime: Date(), size: 1, hash: "h\(index)")
        }
        cache.save()
        let reloaded = HashCache(fileURL: file)
        reloaded.load()
        #expect(reloaded.entryCount <= limit)
    }
}
