/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 扫描范围管理 —— 重复文件/图片管理页的目录范围选择。
 *               默认六个常用用户目录，用户可添加自定义目录（持久化到 UserDefaults）。
 *               范围选择是扫描提速的第一手段：用户按需缩小范围，扫描更快、资源占用更少。
 */

import Foundation
import MacCleanCore
import os

/// 扫描范围选项
public struct ScanScope: Identifiable, Hashable, Codable, Sendable {
    public var id: String { path }
    public let path: String
    public let title: String

    public init(path: String, title: String) {
        self.path = path
        self.title = title
    }
}

/// 扫描范围管理
public enum ScanScopes {

    private static let customKey = "macclean.customScanScopes"

    /// 默认常用目录
    public static let defaults: [ScanScope] = [
        ScanScope(path: NSHomeDirectory() + "/Desktop", title: "桌面"),
        ScanScope(path: NSHomeDirectory() + "/Documents", title: "文档"),
        ScanScope(path: NSHomeDirectory() + "/Downloads", title: "下载"),
        ScanScope(path: NSHomeDirectory() + "/Pictures", title: "图片"),
        ScanScope(path: NSHomeDirectory() + "/Movies", title: "影片"),
        ScanScope(path: NSHomeDirectory() + "/Music", title: "音乐")
    ]

    /// 用户添加的自定义目录
    public static func custom() -> [ScanScope] {
        guard let paths = UserDefaults.standard.stringArray(forKey: customKey) else { return [] }
        return paths.map { ScanScope(path: $0, title: URL(fileURLWithPath: $0).lastPathComponent) }
    }

    /// 全部可选范围（默认 + 自定义）
    public static func all() -> [ScanScope] {
        defaults + custom()
    }

    /// 添加自定义目录（去重）
    public static func addCustom(_ path: String) {
        var paths = UserDefaults.standard.stringArray(forKey: customKey) ?? []
        guard !paths.contains(path) else { return }
        paths.append(path)
        UserDefaults.standard.set(paths, forKey: customKey)
        MacLog.service.infoPub("[扫描范围] 新增自定义目录：\(path)")
    }

    /// 移除自定义目录
    public static func removeCustom(_ path: String) {
        var paths = UserDefaults.standard.stringArray(forKey: customKey) ?? []
        paths.removeAll { $0 == path }
        UserDefaults.standard.set(paths, forKey: customKey)
    }
}
