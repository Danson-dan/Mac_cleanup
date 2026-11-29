/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 系统保护区判定 —— 引擎层的硬性安全约束。
 *               命中保护区的路径绝不允许删除（SIP 相关目录、系统库、卷根目录等）；
 *               用户主目录之外的路径标记为"需要管理员权限"。
 *               注意：这是最后一道防线，规则层也要避免产出这些路径，但这里兜底拒绝。
 */

import Foundation

/// 系统保护区判定器
public enum ProtectedPaths {
    /// 完全禁止删除的前缀（大小写不敏感前缀匹配）
    private static let forbiddenPrefixes: [String] = [
        "/System",
        "/bin",
        "/sbin",
        "/etc",
        "/dev",
        "/usr",              // 例外：/usr/local 子树放行（Homebrew 用户域）
        "/private/var",      // 系统数据（含 /private/var/db receipts 等）
        "/private/etc",
        "/Library/Apple",
        "/Volumes"           // 卷根及其下挂载点管理，不允许整树删除（废纸篓规则单独处理）
    ]

    /// 不允许删除的"目录本身"（其内容可以按规则清理）—— 存小写形式，比较统一用小写
    private static let protectedNodes: Set<String> = [
        "/",
        "/applications",
        "/library",
        "/usr/local",
        "/opt"
    ]

    /// 判定一个路径是否命中保护区
    /// - Returns: 命中返回中文原因，未命中返回 nil
    public static func protectionReason(for url: URL) -> String? {
        // 统一小写比较（macOS 文件系统大小写不敏感，前缀表也一并转小写）
        var path = url.standardizedFileURL.path(percentEncoded: false).lowercased()
        // 边界情况：目录 URL 标准化后带尾斜杠（如 "/Applications/"），统一去掉再比较（根目录 "/" 保留）
        if path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }

        // 用户主目录：自身与顶层 Library 目录不允许删除
        let home = NSHomeDirectory().lowercased()
        if path == home || path == home + "/library" {
            return "用户主目录 / Library 根目录受保护"
        }

        // 精确保护节点
        if protectedNodes.contains(path) {
            return "系统目录本身受保护：\(path)"
        }

        // 前缀禁删区（/usr/local 特例放行）
        if path.hasPrefix("/usr/local") {
            return nil
        }
        for prefix in forbiddenPrefixes {
            let lowerPrefix = prefix.lowercased()
            if path.hasPrefix(lowerPrefix + "/") || path == lowerPrefix {
                return "命中系统保护区前缀：\(prefix)"
            }
        }

        return nil
    }

    /// 判定删除该路径是否需要管理员权限（主目录之外的用户级系统域，如 /Library、/Applications 下内容）
    public static func requiresPrivilege(for url: URL) -> Bool {
        let path = url.standardizedFileURL.path(percentEncoded: false)
        if path.hasPrefix(NSHomeDirectory() + "/") { return false }
        if path.hasPrefix("/usr/local/") { return false }   // Homebrew 通常用户可写
        if protectionReason(for: url) != nil { return false } // 保护区根本不允许操作
        return true
    }
}
