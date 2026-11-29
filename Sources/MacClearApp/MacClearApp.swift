/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: MacClear GUI 入口 —— SwiftUI App 生命周期。
 *               注意：启动时初始化恢复区（加载清单 + 清理过期条目），这是所有模块清理的前提。
 */

import SwiftUI
import MacClearCore
import RestoreKit
import MacClearServices
import os

@main
struct MacClearApp: App {

    /// 根视图模型（页面导航与共享服务）
    @State private var appViewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            MainView()
                .environment(appViewModel)
                .frame(minWidth: 980, minHeight: 640)
        }

        Settings {
            SettingsView()
                .frame(width: 480, height: 420)
        }
    }
}

/// 根视图模型：页面选择 + 全局共享的恢复区实例
@Observable
@MainActor
final class AppViewModel {

    /// 当前选中页面
    var page: Page = .dashboard

    /// 全局唯一恢复区（所有模块共用，保证清单一致）
    let restoreBin = RestoreBin()

    init() {
        Task {
            // 启动初始化：加载清单 + 清理过期条目
            do {
                try AppDirectories.ensureCreated()
                await restoreBin.loadManifest()
                let purged = try await restoreBin.purgeExpired()
                MacLog.app.infoPub("[应用] 启动初始化完成，恢复区过期清理 \(purged) 条")
            } catch {
                MacLog.app.faultPub("[应用] 启动初始化失败：\(error.localizedDescription)")
            }
        }
    }
}

/// 侧边栏页面枚举
enum Page: String, Hashable, CaseIterable {
    case dashboard = "概览"
    case systemClean = "系统清理"
    case aiCache = "AI 缓存"
    case uninstall = "应用卸载"
    case largeFiles = "大文件"
    case duplicates = "重复文件"
    case images = "图片管理"
    case restoreBin = "恢复站"

    /// SF Symbol 图标
    var symbolName: String {
        switch self {
        case .dashboard: return "gauge.with.dotted.needle"
        case .systemClean: return "sparkles"
        case .aiCache: return "cpu"
        case .uninstall: return "shippingbox"
        case .largeFiles: return "doc.badge.magnifyingglass"
        case .duplicates: return "square.on.square"
        case .images: return "photo.on.rectangle"
        case .restoreBin: return "trash.circle"
        }
    }

    /// 中文描述（侧边栏副标题）
    var subtitle: String {
        switch self {
        case .dashboard: return "磁盘与可回收空间总览"
        case .systemClean: return "缓存/日志/开发工具垃圾"
        case .aiCache: return "AI 工具目录扫描与清理"
        case .uninstall: return "卸载应用并清理残留"
        case .largeFiles: return "找出占空间的大文件"
        case .duplicates: return "内容相同的重复文件"
        case .images: return "相似图片与截图清理"
        case .restoreBin: return "30 天可还原的清理记录"
        }
    }
}
