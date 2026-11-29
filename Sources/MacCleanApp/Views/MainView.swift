/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 主视图 —— 左侧导航 + 右侧详情的经典布局，按选中页面切换详情。
 */

import SwiftUI
import MacCleanCore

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
        .navigationTitle("MacClean")
    }

    /// 侧边栏
    private var sidebar: some View {
        @Bindable var appViewModel = appViewModel

        return List(selection: $appViewModel.page) {
            ForEach(Page.allCases, id: \.self) { page in
                HStack(spacing: 8) {
                    PageIcon(page: page)
                        .frame(width: 18, height: 18)
                    Text(page.rawValue)
                }
                .tag(page)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("MacClean v0.1.0")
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
        case .uninstall: UninstallView()
        case .aiCache: AICacheView()
        case .largeFiles: LargeFilesView()
        case .duplicates: DuplicatesView()
        case .images: ImagesView()
        }
    }
}

/// 侧边栏页面图标（大文件 = 文件图标 + Big 字样；其余用 SF Symbol）
struct PageIcon: View {
    let page: Page

    var body: some View {
        switch page {
        case .largeFiles:
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: "doc")
                    .font(.system(size: 14))
                Text("Big")
                    .font(.system(size: 6, weight: .heavy))
                    .foregroundStyle(.tint)
                    .offset(x: 5, y: 4)
            }
        default:
            Image(systemName: page.symbolName)
                .font(.system(size: 14))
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
