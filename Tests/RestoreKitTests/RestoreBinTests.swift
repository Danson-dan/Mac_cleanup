/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 受管废纸篓核心流程单元测试（Swift Testing）—— 移入/重名/还原/过期清理/保护区拒绝。
 *               注意：测试全部使用临时目录，绝不动真实 ~/Library。
 */

import Foundation
import Testing
@testable import MacClearCore
@testable import RestoreKit

@Suite("受管废纸篓")
struct RestoreBinTests {

    /// 每个用例独立的临时沙箱
    struct Sandbox {
        let root: URL
        let bin: RestoreBin
        let binDir: URL
        let manifestURL: URL

        init() {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("macclear-tests-\(UUID().uuidString)", isDirectory: true)
            binDir = root.appendingPathComponent("RestoreBin", isDirectory: true)
            manifestURL = root.appendingPathComponent("manifest.json", isDirectory: false)
            try? FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
            bin = RestoreBin(binDirectory: binDir, manifestURL: manifestURL, retentionDays: 30)
        }

        func cleanup() {
            try? FileManager.default.removeItem(at: root)
        }
    }

    /// 移入普通文件后：原位置消失、恢复区出现、清单有条目
    @Test("移入普通文件")
    func moveInFile() async throws {
        let sandbox = Sandbox()
        defer { sandbox.cleanup() }
        await sandbox.bin.loadManifest()

        let file = sandbox.root.appendingPathComponent("sample.log")
        try "hello macclear".write(to: file, atomically: true, encoding: .utf8)

        let entries = try await sandbox.bin.moveIn(items: [file], kind: .file, sourceNote: "测试移入")

        #expect(entries.count == 1)
        #expect(!FileManager.default.fileExists(atPath: file.path), "原文件应已被移走")
        #expect(FileManager.default.fileExists(atPath: entries[0].trashPath), "恢复区应有文件")
        let all = await sandbox.bin.allEntries()
        #expect(all.count == 1)
    }

    /// 同名文件连续移入两次：第二次必须自动改名，绝不覆盖
    @Test("重名自动改名")
    func moveInNameCollision() async throws {
        let sandbox = Sandbox()
        defer { sandbox.cleanup() }
        await sandbox.bin.loadManifest()

        let first = sandbox.root.appendingPathComponent("dup.txt")
        let second = sandbox.root.appendingPathComponent("dup.txt")
        try "1".write(to: first, atomically: true, encoding: .utf8)
        _ = try await sandbox.bin.moveIn(items: [first], kind: .file, sourceNote: "测试")
        try "2".write(to: second, atomically: true, encoding: .utf8)

        _ = try await sandbox.bin.moveIn(items: [second], kind: .file, sourceNote: "测试")

        let all = await sandbox.bin.allEntries()
        #expect(all.count == 2, "两次移入都应产生条目")
        var contents = Set<String>()
        for entry in all {
            #expect(FileManager.default.fileExists(atPath: entry.trashPath))
            contents.insert(try String(contentsOf: URL(fileURLWithPath: entry.trashPath), encoding: .utf8))
        }
        #expect(contents == Set(["1", "2"]), "两次移入的内容都必须完好保留")
    }

    /// 保护区路径必须被硬拒绝，且不产生清单条目
    @Test("保护区硬拒绝")
    func protectedPathRejected() async throws {
        let sandbox = Sandbox()
        defer { sandbox.cleanup() }
        await sandbox.bin.loadManifest()

        do {
            _ = try await sandbox.bin.moveIn(items: [URL(fileURLWithPath: "/System/Library/Fake")], kind: .directory, sourceNote: "测试")
            Issue.record("保护区路径应抛出错误")
        } catch let error as MacClearError {
            guard case .protectedPath = error else {
                Issue.record("错误类型应为 protectedPath，实际：\(error)")
                return
            }
        }
        let all = await sandbox.bin.allEntries()
        #expect(all.isEmpty, "拒绝后不应产生任何条目")
    }

    /// 还原：文件回到原位置，清单条目移除
    @Test("还原到原位置")
    func restore() async throws {
        let sandbox = Sandbox()
        defer { sandbox.cleanup() }
        await sandbox.bin.loadManifest()

        let file = sandbox.root.appendingPathComponent("restore-me.txt")
        try "data".write(to: file, atomically: true, encoding: .utf8)
        let entries = try await sandbox.bin.moveIn(items: [file], kind: .file, sourceNote: "测试")

        try await sandbox.bin.restore(entryID: entries[0].id)

        #expect(FileManager.default.fileExists(atPath: file.path), "文件应回到原位置")
        let all = await sandbox.bin.allEntries()
        #expect(all.isEmpty, "清单应清空")
    }

    /// 原位置已被同名新文件占用时，还原必须改名放置，不覆盖
    @Test("还原冲突不覆盖")
    func restoreWithOccupiedTarget() async throws {
        let sandbox = Sandbox()
        defer { sandbox.cleanup() }
        await sandbox.bin.loadManifest()

        let file = sandbox.root.appendingPathComponent("conflict.txt")
        try "old".write(to: file, atomically: true, encoding: .utf8)
        let entries = try await sandbox.bin.moveIn(items: [file], kind: .file, sourceNote: "测试")

        // 模拟用户在原位置又创建了同名新文件
        try "new".write(to: file, atomically: true, encoding: .utf8)

        try await sandbox.bin.restore(entryID: entries[0].id)

        let current = try String(contentsOf: file, encoding: .utf8)
        #expect(current == "new", "原位置新文件不能被覆盖")
        let restored = try FileManager.default.contentsOfDirectory(atPath: sandbox.root.path)
            .filter { $0.hasPrefix("conflict") && $0 != "conflict.txt" }
        #expect(restored.count == 1, "旧文件应以改名方式还原回来")
    }

    /// 过期清理：只清理超过保留期的条目
    @Test("过期清理")
    func purgeExpired() async throws {
        let sandbox = Sandbox()
        defer { sandbox.cleanup() }
        await sandbox.bin.loadManifest()

        // 手写一条 40 天前的旧记录 + 移入一条新鲜记录
        let oldFile = sandbox.binDir.appendingPathComponent("old.txt")
        try "old".write(to: oldFile, atomically: true, encoding: .utf8)
        let oldEntry = RestoreEntry(
            id: "old-1",
            originalPath: sandbox.root.appendingPathComponent("old.txt").path,
            trashPath: oldFile.path,
            displayName: "old.txt",
            sizeBytes: 4,
            movedAt: Date().addingTimeInterval(-40 * 86400),
            kind: .file,
            sourceNote: "测试"
        )
        let freshFile = sandbox.root.appendingPathComponent("fresh.txt")
        try "fresh".write(to: freshFile, atomically: true, encoding: .utf8)
        _ = try await sandbox.bin.moveIn(items: [freshFile], kind: .file, sourceNote: "测试")
        let freshEntry = await sandbox.bin.allEntries().first!

        // 覆写清单：一条过期 + 一条新鲜，再重新加载（日期编码必须与清单格式一致：iso8601）
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let manifestData = try encoder.encode([oldEntry, freshEntry])
        try manifestData.write(to: sandbox.manifestURL, options: .atomic)
        let bin2 = RestoreBin(binDirectory: sandbox.binDir, manifestURL: sandbox.manifestURL, retentionDays: 30)
        await bin2.loadManifest()

        let purged = try await bin2.purgeExpired()

        #expect(purged == 1, "只应清理过期的 1 条")
        #expect(!FileManager.default.fileExists(atPath: oldFile.path), "过期文件应被删除")
        #expect(FileManager.default.fileExists(atPath: freshEntry.trashPath), "新鲜文件必须保留")
    }
}
