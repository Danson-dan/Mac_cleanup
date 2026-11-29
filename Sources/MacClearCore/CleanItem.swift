/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 清理项统一数据模型 —— 所有扫描模块（系统垃圾/AI 缓存/大文件/重复文件/图片/卸载残留）
 *               的产物都归一化为 CleanItem，UI 与清理流程只认这一种类型。
 *               注意：id 用路径字符串保证唯一性与可还原性。
 */

import Foundation

/// 清理项来源（哪个扫描模块产出的）
public enum ItemSource: String, Codable, Sendable, CaseIterable {
    case systemRule = "system_rule"           // 系统垃圾规则命中
    case aiAgent = "ai_agent"                 // AI 工具目录扫描
    case largeFile = "large_file"             // 大文件扫描
    case duplicate = "duplicate"              // 重复文件
    case similarImage = "similar_image"       // 相似图片
    case screenshot = "screenshot"            // 截图
    case appLeftover = "app_leftover"         // 应用卸载残留
    case appBundle = "app_bundle"             // 应用本体（卸载时）
    case trash = "trash"                      // 废纸篓
}

/// 统一清理项
public struct CleanItem: Identifiable, Hashable, Codable, Sendable {
    /// 唯一标识：直接用标准化的绝对路径
    public var id: String { path.standardizedFileURL.path(percentEncoded: false) }

    /// 目标路径
    public let path: URL
    /// 展示名（文件名或中文描述）
    public let displayName: String
    /// 逻辑大小（字节）；目录为累计大小
    public let sizeBytes: Int64
    /// 是否为目录
    public let isDirectory: Bool
    /// 安全等级
    public let safety: SafetyLevel
    /// 来源模块
    public let source: ItemSource
    /// 分组标识（规则类别 / AI 工具 id / 重复文件组 id 等）
    public var groupID: String?
    /// 命中的规则 id（可追溯）
    public var ruleID: String?
    /// 中文备注（给用户看的说明，如"超过 14 天的历史会话"）
    public var note: String?
    /// 最后修改时间
    public var modifiedAt: Date?
    /// 是否需要管理员权限才能删除（/Library 等系统域路径）
    public var requiresPrivilege: Bool
    /// 是否为 iCloud 云盘占位文件（内容未下载，绝不能清理）
    public var isICloudPlaceholder: Bool

    public init(
        path: URL,
        displayName: String? = nil,
        sizeBytes: Int64 = 0,
        isDirectory: Bool = false,
        safety: SafetyLevel,
        source: ItemSource,
        groupID: String? = nil,
        ruleID: String? = nil,
        note: String? = nil,
        modifiedAt: Date? = nil,
        requiresPrivilege: Bool = false,
        isICloudPlaceholder: Bool = false
    ) {
        self.path = path
        self.displayName = displayName ?? path.lastPathComponent
        self.sizeBytes = sizeBytes
        self.isDirectory = isDirectory
        self.safety = safety
        self.source = source
        self.groupID = groupID
        self.ruleID = ruleID
        self.note = note
        self.modifiedAt = modifiedAt
        self.requiresPrivilege = requiresPrivilege
        self.isICloudPlaceholder = isICloudPlaceholder
    }
}
