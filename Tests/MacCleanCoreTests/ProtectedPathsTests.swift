/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 保护区判定与安全等级的单元测试（Swift Testing 框架）—— 安全兜底逻辑必须永远有测试覆盖。
 */

import Foundation
import Testing
@testable import MacCleanCore

@Suite("保护区判定")
struct ProtectedPathsTests {

    /// 系统目录前缀必须全部命中保护区
    @Test("系统前缀全部拒绝")
    func systemPrefixesAreProtected() {
        let dangerous = [
            "/System/Library",
            "/usr/bin/ls",
            "/bin/bash",
            "/private/var/db/foo",
            "/Library/Apple/xxx"
        ]
        for path in dangerous {
            #expect(ProtectedPaths.protectionReason(for: URL(fileURLWithPath: path)) != nil, "路径应被判定为保护区：\(path)")
        }
    }

    /// /usr/local 子树是 Homebrew 用户域，必须放行
    @Test("Homebrew 前缀放行")
    func homebrewPrefixIsAllowed() {
        #expect(ProtectedPaths.protectionReason(for: URL(fileURLWithPath: "/usr/local/bin")) == nil)
        #expect(ProtectedPaths.protectionReason(for: URL(fileURLWithPath: "/usr/local/Cellar/foo/1.0")) == nil)
    }

    /// 卷根与受保护目录本身必须拒绝
    @Test("保护节点本身拒绝")
    func protectedNodesRejected() {
        #expect(ProtectedPaths.protectionReason(for: URL(fileURLWithPath: "/")) != nil)
        #expect(ProtectedPaths.protectionReason(for: URL(fileURLWithPath: "/Applications")) != nil)
        #expect(ProtectedPaths.protectionReason(for: URL(fileURLWithPath: "/Library")) != nil)
    }

    /// 用户目录内容放行，但主目录与 ~/Library 本身拒绝
    @Test("用户主目录规则")
    func userHomeRules() {
        let home = NSHomeDirectory()
        #expect(ProtectedPaths.protectionReason(for: URL(fileURLWithPath: home)) != nil)
        #expect(ProtectedPaths.protectionReason(for: URL(fileURLWithPath: home + "/Library")) != nil)
        #expect(ProtectedPaths.protectionReason(for: URL(fileURLWithPath: home + "/Library/Caches")) == nil)
    }

    /// 用户域路径无需特权，系统域路径需要特权
    @Test("特权判定")
    func requiresPrivilege() {
        #expect(!ProtectedPaths.requiresPrivilege(for: URL(fileURLWithPath: NSHomeDirectory() + "/Library/Caches/X")))
        #expect(ProtectedPaths.requiresPrivilege(for: URL(fileURLWithPath: "/Library/Application Support/Foo")))
        #expect(!ProtectedPaths.requiresPrivilege(for: URL(fileURLWithPath: "/System/Library"))) // 保护区直接不允许，不谈特权
    }
}

@Suite("安全等级")
struct SafetyLevelTests {

    /// 默认勾选规则：仅 safe 默认勾选
    @Test("默认勾选")
    func defaultSelection() {
        #expect(SafetyLevel.safe.isDefaultSelected)
        #expect(!SafetyLevel.review.isDefaultSelected)
        #expect(!SafetyLevel.danger.isDefaultSelected)
    }

    /// danger 必须要求显式解锁
    @Test("danger 需解锁")
    func requiresUnlock() {
        #expect(SafetyLevel.danger.requiresUnlock)
        #expect(!SafetyLevel.safe.requiresUnlock)
        #expect(!SafetyLevel.review.requiresUnlock)
    }

    /// 风险排序：safe < review < danger
    @Test("风险排序")
    func ordering() {
        #expect(SafetyLevel.safe < SafetyLevel.review)
        #expect(SafetyLevel.review < SafetyLevel.danger)
    }
}
