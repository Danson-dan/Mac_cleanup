/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 规则引擎单元测试（Swift Testing）—— 内置规则加载、路径展开/通配、求值过滤逻辑。
 */

import Foundation
import Testing
@testable import MacCleanCore
@testable import RuleKit

@Suite("路径展开工具")
struct PathExpanderTests {

    /// ~ 必须展开到真实用户主目录
    @Test("波浪号展开")
    func tildeExpansion() {
        #expect(PathExpander.expand("~/Library/Caches") == NSHomeDirectory() + "/Library/Caches")
        #expect(PathExpander.expand("~") == NSHomeDirectory())
        #expect(PathExpander.expand("/absolute/path") == "/absolute/path")
        #expect(PathExpander.expand("$HOME/.npm") == NSHomeDirectory() + "/.npm")
    }

    /// 通配匹配
    @Test("通配匹配")
    func globMatching() {
        #expect(PathExpander.matchGlob(pattern: "*", text: "anything"))
        #expect(PathExpander.matchGlob(pattern: "com.*.plist", text: "com.tencent.xinWeChat.plist"))
        #expect(PathExpander.matchGlob(pattern: "foo?bar", text: "foo1bar"))
        #expect(!PathExpander.matchGlob(pattern: "foo?bar", text: "foo12bar"))
        // 正则特殊字符不能被误当通配符
        #expect(PathExpander.matchGlob(pattern: "com.apple.[re].plist", text: "com.apple.[re].plist"))
    }
}

@Suite("规则库加载")
struct RuleLibraryTests {

    /// 内置规则必须能加载且 id 唯一
    @Test("内置规则加载")
    func loadBuiltinRules() {
        let library = RuleLibrary.load()
        #expect(library.rules.count > 10, "内置规则应不少于 10 条")

        let ids = library.rules.map(\.id)
        #expect(ids.count == Set(ids).count, "规则 id 必须唯一")

        for rule in library.rules {
            #expect(!rule.paths.isEmpty, "规则 \(rule.id) 缺少路径")
            #expect(!rule.title.isEmpty, "规则 \(rule.id) 缺少中文标题")
        }
    }

    /// 按类别过滤
    @Test("按类别过滤")
    func filterByCategory() {
        let library = RuleLibrary.load()
        let devRules = library.rules(in: .devTools)
        #expect(!devRules.isEmpty)
        #expect(devRules.allSatisfy { $0.category == .devTools })
    }
}

@Suite("规则求值器")
struct RuleEvaluatorTests {

    /// 构建临时沙箱目录
    private func makeSandbox() -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("macclean-rule-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// 通配规则命中目录下所有子项
    @Test("通配求值")
    func globRuleProducesCandidates() async {
        let root = makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }
        try? FileManager.default.createDirectory(at: root.appendingPathComponent("cache-a"), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: root.appendingPathComponent("cache-b"), withIntermediateDirectories: true)

        let rule = CleanupRule(
            id: "test-glob",
            category: .systemCache,
            title: "测试缓存",
            paths: [root.path + "/*"],
            safety: .safe,
            note: "测试"
        )

        let items = await RuleEvaluator.evaluate(rules: [rule])
        #expect(items.count == 2, "应命中两个子目录")
        #expect(Set(items.map { $0.path.lastPathComponent }) == Set(["cache-a", "cache-b"]))
        #expect(items.first?.safety == .safe)
        #expect(items.first?.source == .systemRule)
        #expect(items.first?.ruleID == "test-glob")
    }

    /// minAgeDays 过滤：新文件不产出候选
    @Test("年龄过滤")
    func ageFilter() async throws {
        let root = makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }
        let newFile = root.appendingPathComponent("fresh.txt")
        try "new".write(to: newFile, atomically: true, encoding: .utf8)

        let rule = CleanupRule(
            id: "test-age",
            category: .logs,
            title: "测试日志",
            paths: [newFile.path],
            minAgeDays: 7,
            safety: .safe
        )

        let items = await RuleEvaluator.evaluate(rules: [rule])
        #expect(items.isEmpty, "刚创建的文件不应被 7 天阈值规则命中")
    }

    /// maxSizeBytes 过滤：超过大小上限的文件不产出候选（防误删超大文件）
    @Test("大小上限过滤")
    func sizeLimitFilter() async throws {
        let root = makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }
        let big = root.appendingPathComponent("big.bin")
        let small = root.appendingPathComponent("small.bin")
        try String(repeating: "x", count: 2000).write(to: big, atomically: true, encoding: .utf8)
        try "tiny".write(to: small, atomically: true, encoding: .utf8)

        let rule = CleanupRule(
            id: "test-size",
            category: .systemCache,
            title: "测试大小上限",
            paths: [root.path + "/*"],
            maxSizeBytes: 1000,
            safety: .safe
        )

        let items = await RuleEvaluator.evaluate(rules: [rule])
        #expect(items.count == 1, "超过 1000 字节的文件应被跳过")
        #expect(items.first?.path.lastPathComponent == "small.bin")
    }

    /// exclude 排除项生效
    @Test("排除项生效")
    func exclude() async {
        let root = makeSandbox()
        defer { try? FileManager.default.removeItem(at: root) }
        let keep = root.appendingPathComponent("keep-me")
        let clean = root.appendingPathComponent("clean-me")
        try? FileManager.default.createDirectory(at: keep, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: clean, withIntermediateDirectories: true)

        let rule = CleanupRule(
            id: "test-exclude",
            category: .systemCache,
            title: "测试排除",
            paths: [root.path + "/*"],
            exclude: [keep.path],
            safety: .safe
        )

        let items = await RuleEvaluator.evaluate(rules: [rule])
        #expect(items.count == 1)
        #expect(items.first?.path.lastPathComponent == "clean-me")
    }

    /// 保护区路径即使规则写错也不会产出候选
    @Test("保护区不产出")
    func protectedPathNeverProduced() async {
        let rule = CleanupRule(
            id: "test-protected",
            category: .systemCache,
            title: "不该命中",
            paths: ["/System/Library/*"],
            safety: .safe
        )
        let items = await RuleEvaluator.evaluate(rules: [rule])
        #expect(items.isEmpty, "保护区路径绝不允许进入候选列表")
    }
}
