/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: MacClean GUI 入口 —— SwiftUI App 生命周期。
 *               注意：启动时初始化恢复区（加载清单 + 清理过期条目），这是所有模块清理的前提。
 */

import SwiftUI
import MacCleanCore
import RestoreKit
import MacCleanServices
import os

@main
struct MacCleanApp: App {

    /// 根视图模型（页面导航与共享服务）
    @State private var appViewModel = AppViewModel()

    var body: some Scene {
        WindowGroup(id: "main") {
            MainView()
                .environment(appViewModel)
                .frame(minWidth: 1020, minHeight: 620)
                .preferredColorScheme(.dark)
        }

        Settings {
            SettingsView()
                .frame(width: 480, height: 420)
        }

        MenuBarExtra {
            MenuBarContentView()
        } label: {
            Image(systemName: "sparkles")
        }
        .menuBarExtraStyle(.window)
    }
}

/// 菜单栏面板内容：磁盘余量 + 快速清理 + 快捷入口
struct MenuBarContentView: View {

    @Environment(\.openWindow) private var openWindow
    @State private var disk = DiskOverview(totalCapacityBytes: 0, freeBytes: 0)
    @State private var quickCleanStatus = ""
    @State private var isCleaning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "sparkles").foregroundStyle(.tint)
                Text("MacClean").font(.headline)
            }
            Text("磁盘可用 \(ByteSize.humanReadable(disk.freeBytes)) / 共 \(ByteSize.humanReadable(disk.totalCapacityBytes))")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            Button {
                Task { await quickClean() }
            } label: {
                HStack {
                    if isCleaning { ProgressView().controlSize(.mini) }
                    Text(isCleaning ? "清理中…" : "快速清理安全垃圾")
                }
            }
            .disabled(isCleaning)
            if !quickCleanStatus.isEmpty {
                Text(quickCleanStatus)
                    .font(.caption2)
                    .foregroundStyle(.green)
            }

            Divider()

            Button("打开主窗口") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            Button("退出 MacClean") { NSApp.terminate(nil) }
        }
        .padding(12)
        .frame(width: 240)
        .task { disk = DiskOverviewService.load() }
    }

    /// 一键清理 safe 级系统垃圾（菜单栏快捷操作）
    private func quickClean() async {
        isCleaning = true
        quickCleanStatus = ""
        let restoreBin = RestoreBin()
        await restoreBin.loadManifest()
        let service = SystemCleanService(restoreBin: restoreBin)
        let scanResult = await service.scan(includeReview: false)
        let safeItems = scanResult.items.filter { $0.safety == .safe }
        guard !safeItems.isEmpty else {
            quickCleanStatus = "没有可清理项，很干净 ✨"
            isCleaning = false
            return
        }
        let result = await service.clean(items: safeItems)
        quickCleanStatus = "已释放 \(ByteSize.humanReadable(result.freedBytes))"
        isCleaning = false
        disk = DiskOverviewService.load()
        MacLog.app.infoPub("[菜单栏] 快速清理完成：\(result.movedCount) 项 \(ByteSize.humanReadable(result.freedBytes))")
    }
}

/// 根视图模型：页面选择 + 全局共享的恢复区实例
@Observable
@MainActor
final class AppViewModel {

    /// 当前选中页面（nil = 首页网格）
    var page: Page?

    /// 全局唯一恢复区（所有模块共用，保证清单一致）
    let restoreBin = RestoreBin()

    init() {
        Task {
            // 启动初始化：加载清单 + 清理过期条目
            do {
                try AppDirectories.ensureCreated()
                WinterEffectsController.shared.apply() // 恢复冬季特效开关状态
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
    case systemClean = "系统清理"
    case aiCache = "AI 缓存"
    case uninstall = "应用卸载"
    case largeFiles = "大文件"
    case spaceAnalysis = "空间分析"
    case duplicates = "重复文件"
    case images = "图片管理"
    case launchItems = "启动项管理"
    case restoreBin = "恢复站"

    /// SF Symbol 图标
    var symbolName: String {
        switch self {
        case .systemClean: return "sparkles"
        case .aiCache: return "cpu"
        case .uninstall: return "shippingbox"
        case .largeFiles: return "doc"                // 大文件：文件图标（侧边栏叠加 Big 字样）
        case .spaceAnalysis: return "chart.pie.fill" // 空间分析：占比饼图
        case .duplicates: return "square.on.square"
        case .images: return "photo.on.rectangle"
        case .launchItems: return "rocket"
        case .restoreBin: return "trash.circle"
        }
    }

    /// 中文描述（侧边栏副标题）
    var subtitle: String {
        switch self {
        case .systemClean: return "缓存/日志/开发工具垃圾"
        case .aiCache: return "AI 工具目录扫描与清理"
        case .uninstall: return "卸载应用并清理残留"
        case .largeFiles: return "找出占空间的大文件"
        case .spaceAnalysis: return "磁盘占用可视化与钻取"
        case .duplicates: return "内容相同的重复文件"
        case .images: return "相似图片与截图清理"
        case .launchItems: return "管理登录与后台启动项"
        case .restoreBin: return "30 天可还原的清理记录"
        }
    }
}
