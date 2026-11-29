/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 恢复区条目模型 —— 记录每个被移入受管废纸篓的项：
 *               原路径、现路径、大小、时间、类型、可选的 plist 备份路径。
 *               全部 Codable 持久化到 restore_manifest.json，用于还原与过期清理。
 */

import Foundation

/// 恢复区条目类型
public enum RestoreEntryKind: String, Codable, Sendable {
    case file        // 普通文件
    case directory   // 目录
    case appBundle   // 应用 .app 包
    case plistBackup // Preferences 的 plist（删除前的备份副本）
}

/// 恢复区条目
public struct RestoreEntry: Identifiable, Codable, Sendable, Hashable {
    /// 唯一 id（UUID 字符串）
    public let id: String
    /// 原始路径（还原的目标位置）
    public let originalPath: String
    /// 当前在恢复区内的路径
    public let trashPath: String
    /// 展示名
    public let displayName: String
    /// 大小（字节）
    public let sizeBytes: Int64
    /// 移入时间
    public let movedAt: Date
    /// 类型
    public let kind: RestoreEntryKind
    /// 关联的来源说明（哪个模块删的，中文）
    public let sourceNote: String
    /// 关联的 plist 备份条目 id（卸载应用时指向其配置备份）
    public var relatedBackupID: String?
}
