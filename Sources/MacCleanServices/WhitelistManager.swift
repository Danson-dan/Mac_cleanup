/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 白名单管理 —— 用户标记"永不扫描/永不清理"的路径，持久化到 UserDefaults。
 *               白名单优先级最高：扫描过滤 + 清理双重拦截，用户明确的意愿必须尊重。
 */

import Foundation
import MacCleanCore
import os

/// 白名单管理器
public struct WhitelistManager: Sendable {

    /// UserDefaults 键名
    private static let storageKey = "macclean.whitelist.paths"
    /// danger 解锁键名
    private static let dangerUnlockKey = "macclean.danger.unlocked"

    /// 读取全部白名单路径（标准化后的前缀）
    public static func allPaths() -> [String] {
        UserDefaults.standard.stringArray(forKey: storageKey) ?? []
    }

    /// 添加白名单路径
    public static func add(path: String) {
        var current = allPaths()
        let normalized = URL(fileURLWithPath: PathExpander.expand(path)).standardizedFileURL.path
        guard !current.contains(normalized) else {
            MacLog.service.infoPub("[白名单] 路径已在白名单中：\(normalized)")
            return
        }
        current.append(normalized)
        UserDefaults.standard.set(current, forKey: storageKey)
        MacLog.service.infoPub("[白名单] 新增白名单路径：\(normalized)，当前共 \(current.count) 条")
    }

    /// 移除白名单路径
    public static func remove(path: String) {
        var current = allPaths()
        let normalized = URL(fileURLWithPath: PathExpander.expand(path)).standardizedFileURL.path
        current.removeAll { $0 == normalized }
        UserDefaults.standard.set(current, forKey: storageKey)
        MacLog.service.infoPub("[白名单] 移除白名单路径：\(normalized)，当前共 \(current.count) 条")
    }

    /// 判断某清理项是否命中白名单（前缀匹配）
    public static func isWhitelisted(_ item: CleanItem) -> Bool {
        let itemPath = item.path.standardizedFileURL.path
        return allPaths().contains { itemPath == $0 || itemPath.hasPrefix($0 + "/") }
    }

    /// danger 级是否已解锁（设置页开关）
    public static var isDangerUnlocked: Bool {
        get { UserDefaults.standard.bool(forKey: dangerUnlockKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: dangerUnlockKey)
            MacLog.service.infoPub("[白名单] danger 解锁状态：\(newValue ? "已解锁" : "已锁定")")
        }
    }
}
