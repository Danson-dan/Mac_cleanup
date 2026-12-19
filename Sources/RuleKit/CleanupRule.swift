/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 系统垃圾清理规则模型 —— JSON 外置、代码解释，规则与引擎完全解耦。
 *               每条规则：目标路径（支持 ~ 与末层通配）、安全等级、可选条件（最小文件年龄、应用未运行）、排除项。
 *               注意：新增规则只改 JSON，不动代码；规则 id 全局唯一。
 */

import Foundation
import AppKit
import MacCleanCore

/// 清理规则类别（UI 分组用）
public enum CleanCategory: String, Codable, Sendable, CaseIterable {
    case systemCache = "system_cache"      // 系统缓存
    case logs = "logs"                     // 日志与诊断
    case devTools = "dev_tools"            // 开发工具
    case packageManager = "package_manager"// 包管理器缓存
    case browserCache = "browser_cache"    // 浏览器缓存
    case buildArtifacts = "build_artifacts"// 构建产物
    case trash = "trash"                   // 废纸篓

    /// 中文分组标题
    public var title: String {
        switch self {
        case .systemCache: return "系统缓存"
        case .logs: return "日志与诊断"
        case .devTools: return "开发工具"
        case .packageManager: return "包管理器"
        case .browserCache: return "浏览器缓存"
        case .buildArtifacts: return "构建产物"
        case .trash: return "废纸篓"
        }
    }
}

/// 一条系统垃圾清理规则
public struct CleanupRule: Codable, Identifiable, Sendable, Hashable {
    /// 全局唯一 id
    public let id: String
    /// 类别
    public let category: CleanCategory
    /// 中文标题（展示给用户）
    public let title: String
    /// 目标路径列表（支持 ~ 展开与末层通配）
    public let paths: [String]
    /// 排除路径前缀（标准化后前缀匹配）
    public let exclude: [String]
    /// 文件最小年龄（天）：0 表示不限制；>0 表示只清理超过 N 天未修改的内容
    public let minAgeDays: Int
    /// 需要这些应用未在运行（进程名，如 Xcode）
    public let requiredAppsNotRunning: [String]
    /// 单文件大小上限（字节）：nil 表示不限制；>0 表示跳过超过该大小的文件（防误删超大文件被误判为缓存）
    public let maxSizeBytes: Int64?
    /// 安全等级
    public let safety: SafetyLevel
    /// 中文备注（给用户看的说明）
    public let note: String

    enum CodingKeys: String, CodingKey {
        case id, category, title, paths, exclude, note, safety
        case minAgeDays = "min_age_days"
        case requiredAppsNotRunning = "required_apps_not_running"
        case maxSizeBytes = "max_size_bytes"
    }

    /// 宽松解码：exclude/条件字段缺省时给默认值
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        category = try container.decode(CleanCategory.self, forKey: .category)
        title = try container.decode(String.self, forKey: .title)
        paths = try container.decode([String].self, forKey: .paths)
        exclude = try container.decodeIfPresent([String].self, forKey: .exclude) ?? []
        minAgeDays = try container.decodeIfPresent(Int.self, forKey: .minAgeDays) ?? 0
        requiredAppsNotRunning = try container.decodeIfPresent([String].self, forKey: .requiredAppsNotRunning) ?? []
        maxSizeBytes = try container.decodeIfPresent(Int64.self, forKey: .maxSizeBytes)
        safety = try container.decode(SafetyLevel.self, forKey: .safety)
        note = try container.decodeIfPresent(String.self, forKey: .note) ?? ""
    }

    /// 手写 init（测试与服务层构造用）
    public init(
        id: String,
        category: CleanCategory,
        title: String,
        paths: [String],
        exclude: [String] = [],
        minAgeDays: Int = 0,
        requiredAppsNotRunning: [String] = [],
        maxSizeBytes: Int64? = nil,
        safety: SafetyLevel,
        note: String = ""
    ) {
        self.id = id
        self.category = category
        self.title = title
        self.paths = paths
        self.exclude = exclude
        self.minAgeDays = minAgeDays
        self.requiredAppsNotRunning = requiredAppsNotRunning
        self.maxSizeBytes = maxSizeBytes
        self.safety = safety
        self.note = note
    }
}
