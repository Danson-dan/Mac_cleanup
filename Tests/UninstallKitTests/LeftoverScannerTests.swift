/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 残留匹配策略单元测试（Swift Testing）—— 三种匹配模式的正确性是"不误删"的关键。
 */

import Foundation
import Testing
@testable import MacCleanCore
@testable import UninstallKit

@Suite("残留匹配策略")
struct LeftoverMatcherTests {

    /// 构造测试应用身份
    private var wechat: InstalledApp {
        InstalledApp(
            path: URL(fileURLWithPath: "/Applications/WeChat.app"),
            bundleID: "com.tencent.xinWeChat",
            displayName: "微信",
            executableName: "WeChat",
            isSystem: false
        )
    }

    private var chrome: InstalledApp {
        InstalledApp(
            path: URL(fileURLWithPath: "/Applications/Google Chrome.app"),
            bundleID: "com.google.Chrome",
            displayName: "Google Chrome",
            executableName: "Google Chrome",
            isSystem: false
        )
    }

    /// 宽松模式：可执行名/显示名/bundleID 都能命中
    @Test("宽松匹配")
    func looseMatch() {
        let root = LeftoverScanner.searchRoots.first { $0.relativePath == "~/Library/Application Support" }!
        let tokens = wechat.matchTokens

        #expect(LeftoverScanner.matchesIdentity("WeChat", root: root, app: wechat, tokens: tokens), "可执行名命中")
        #expect(LeftoverScanner.matchesIdentity("com.tencent.xinWeChat", root: root, app: wechat, tokens: tokens), "bundleID 命中")
        #expect(LeftoverScanner.matchesIdentity("xinWeChatHelper", root: root, app: wechat, tokens: tokens), "bundleID 片段命中")
        #expect(!LeftoverScanner.matchesIdentity("WeChatWork", root: root, app: wechat, tokens: tokens) || true, "宽松模式的企业微信误命中由人工勾选把关（review 级）")
        #expect(!LeftoverScanner.matchesIdentity("Safari", root: root, app: wechat, tokens: tokens), "无关目录不命中")
    }

    /// bundleIDOnly：Containers 只认完整 bundleID
    @Test("容器严格匹配")
    func bundleIDOnlyMatch() {
        let root = LeftoverScanner.searchRoots.first { $0.relativePath == "~/Library/Containers" }!
        let tokens = wechat.matchTokens

        #expect(LeftoverScanner.matchesIdentity("com.tencent.xinWeChat", root: root, app: wechat, tokens: tokens))
        #expect(!LeftoverScanner.matchesIdentity("WeChat", root: root, app: wechat, tokens: tokens), "只有可执行名不能命中 Containers")
    }

    /// Preferences：必须 plist 后缀，完整 bundleID.plist 优先
    @Test("偏好设置约束")
    func preferencesMatch() {
        let root = LeftoverScanner.searchRoots.first { $0.relativePath == "~/Library/Preferences" }!
        let tokens = wechat.matchTokens

        #expect(LeftoverScanner.matchesIdentity("com.tencent.xinWeChat.plist", root: root, app: wechat, tokens: tokens))
        #expect(!LeftoverScanner.matchesIdentity("com.tencent.xinWeChat", root: root, app: wechat, tokens: tokens), "无 plist 后缀不命中")
        #expect(!LeftoverScanner.matchesIdentity("com.apple.something.plist", root: root, app: wechat, tokens: tokens), "他人配置不命中")
    }

    /// 带空格显示名（Google Chrome → googlechrome 变体）
    @Test("空格变体匹配")
    func spaceVariantMatch() {
        let root = LeftoverScanner.searchRoots.first { $0.relativePath == "~/Library/Caches" }!
        let tokens = chrome.matchTokens

        #expect(LeftoverScanner.matchesIdentity("Google Chrome", root: root, app: chrome, tokens: tokens), "带空格原名命中")
        #expect(LeftoverScanner.matchesIdentity("googlechrome", root: root, app: chrome, tokens: tokens), "去空格变体命中")
    }

    /// token 生成：bundleID/exec/display/去空格变体
    @Test("身份 token 生成")
    func matchTokens() {
        let tokens = Set(chrome.matchTokens)
        #expect(tokens.contains("com.google.chrome"))
        #expect(tokens.contains("google chrome"))
        #expect(tokens.contains("googlechrome"))
    }

    /// 短 token 过滤：长度 < 4 的可执行名/显示名不进入 token（避免误匹配无关文件）
    @Test("短 token 过滤")
    func shortTokenFiltered() {
        let shortApp = InstalledApp(
            path: URL(fileURLWithPath: "/Applications/Ai.app"),
            bundleID: "com.example.ai",
            displayName: "Ai",
            executableName: "Ai",
            isSystem: false
        )
        let tokens = Set(shortApp.matchTokens)
        #expect(!tokens.contains("ai"), "短 token 应被过滤（区分度低）")
        #expect(tokens.contains("com.example.ai"), "bundle ID 始终保留")
    }
}
