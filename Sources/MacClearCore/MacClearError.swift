/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 全局错误类型 —— 所有模块抛出的错误统一到这里，
 *               错误描述一律中文，直接可展示给用户，避免裸 NSError 透传。
 */

import Foundation

/// MacClear 统一错误
public enum MacClearError: Error, LocalizedError, Sendable {
    /// 路径命中系统保护区（不允许删除）
    case protectedPath(String)
    /// 目标不存在
    case pathNotFound(String)
    /// 无权限（需要完全磁盘访问或管理员权限）
    case permissionDenied(String)
    /// iCloud 占位文件（内容未下载），不允许清理
    case iCloudPlaceholder(String)
    /// 目标正在被应用占用
    case fileInUse(String)
    /// 数据文件损坏（如恢复区清单）
    case dataCorrupted(String)
    /// 恢复失败（原位置冲突等）
    case restoreFailed(String)
    /// 规则文件解析失败
    case ruleInvalid(String)
    /// 其他错误（携带中文说明）
    case custom(String)

    public var errorDescription: String? {
        switch self {
        case .protectedPath(let path):
            return "该路径属于系统保护区，不允许操作：\(path)"
        case .pathNotFound(let path):
            return "目标路径不存在：\(path)"
        case .permissionDenied(let path):
            return "没有权限访问：\(path)（请在系统设置中授予完全磁盘访问权限）"
        case .iCloudPlaceholder(let path):
            return "iCloud 占位文件未下载，已跳过：\(path)"
        case .fileInUse(let path):
            return "目标正在被其他应用占用：\(path)"
        case .dataCorrupted(let detail):
            return "数据文件损坏：\(detail)"
        case .restoreFailed(let detail):
            return "恢复失败：\(detail)"
        case .ruleInvalid(let detail):
            return "规则文件无效：\(detail)"
        case .custom(let message):
            return message
        }
    }
}
