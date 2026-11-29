/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 主视图 —— 左侧导航 + 右侧详情的经典布局，按选中页面切换详情。
 */

import SwiftUI
import MacClearCore

struct MainView: View {

    /// 根视图模型（从环境注入）
    @Environment(AppViewModel.self) private var appViewModel

    var body: some View {
        @Bindable var appViewModel = appViewModel

        NavigationSplitView {
            sidebar
        } detail: {
            detail(for: appViewModel.page)
        }
        .navigationTitle("MacClear")
    }

    /// 侧边栏
    private var sidebar: some View {
        @Bindable var appViewModel = appViewModel

        return List(selection: $appViewModel.page) {
            ForEach(Page.allCases, id: \.self) { page in
                Label(page.rawValue, systemImage: page.symbolName)
                    .tag(page)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("MacClear v0.1.0")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("所有清理项均可还原")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }

    /// 详情区按页面切换（未完成里程碑显示占位说明）
    @ViewBuilder
    private func detail(for page: Page) -> some View {
        switch page {
        case .dashboard: DashboardView()
        case .systemClean: SystemCleanView()
        case .restoreBin: RestoreBinView()
        case .aiCache: ComingSoonView(
            title: "AI 缓存清理",
            milestone: "M2",
            description: "扫描 Claude Code / Codex / Cursor / Ollama / HuggingFace 等 AI 工具目录，本机实测可回收 20GB+"
        )
        case .uninstall: ComingSoonView(
            title: "应用卸载",
            milestone: "M1",
            description: "卸载应用并全路径扫描残留（Application Support / Caches / Preferences / LaunchAgents 等）"
        )
        case .largeFiles: ComingSoonView(
            title: "大文件扫描",
            milestone: "M2",
            description: "元数据级并发遍历，找出 ≥100MB 的大文件，云盘占位文件自动跳过"
        )
        case .duplicates: ComingSoonView(
            title: "重复文件",
            milestone: "M3",
            description: "三阶段哈希（尺寸→部分哈希→全量哈希）精确找出内容相同的文件组"
        )
        case .images: ComingSoonView(
            title: "图片管理",
            milestone: "M3",
            description: "感知哈希聚类相似图片、截图清理、连拍识别"
        )
        }
    }
}

/// 未完成里程碑的占位视图
struct ComingSoonView: View {
    let title: String
    let milestone: String
    let description: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "hammer.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.title2.bold())
            Text("里程碑 \(milestone) · 开发中")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(description)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
