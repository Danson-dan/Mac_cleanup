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

    /// 保护区根目录直接拒绝，产出空摘要
    @Test("保护区根拒绝")
    func protectedRootRejected() async {
        let scanner = DirectoryScanner(root: URL(fileURLWithPath: "/System"))
        var summary: ScanSummary?
        for await event in scanner.scan() {
            if case .finished(let s) = event { summary = s }
        }
        #expect(summary?.pathsScanned == 0)
    }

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
