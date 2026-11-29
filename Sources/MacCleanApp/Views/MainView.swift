/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 主视图 —— 参照"渐变品牌栏 + 暗色卡片网格"布局：
 *               左侧 300pt 渐变面板：logo / 快速清理入口 / 六边形主视觉 / slogan / 开始扫描 CTA；
 *               右侧深空背景：双列模块卡片网格（首页）或二级页面（统一头部 + 返回）。
 *               注意：page 为 nil 显示首页网格，点卡片进入二级页。
 */

import SwiftUI
import MacCleanCore
import MacCleanServices
import RestoreKit

struct MainView: View {

    /// 根视图模型（从环境注入）
    @Environment(AppViewModel.self) private var appViewModel
    /// 快速清理状态
    @State private var quickClean = QuickCleanState()

    var body: some View {
        @Bindable var appViewModel = appViewModel

        HStack(spacing: 0) {
            sidePanel
            contentPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
    }

    // MARK: - 左侧品牌渐变面板

    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 顶部：logo + 快速清理
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(.white.opacity(0.18))
                    Image(systemName: "sparkles")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 32, height: 32)

                Text("MacClean")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)

                Spacer()

                Button {
                    Task { await quickClean.run() }
                } label: {
                    HStack(spacing: 5) {
                        if quickClean.isRunning {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text("轻量清理")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.22), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(quickClean.isRunning)
                .help("一键清理安全级系统垃圾（进入恢复区可还原）")
            }

            // 中部：主视觉 + slogan
            Spacer()
            HexagonArtwork()
                .frame(maxWidth: .infinity)
            VStack(spacing: 8) {
                Text("畅快清理，清爽一下")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                Text("安全扫描缓存、日志与应用残留")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.75))
                if !quickClean.status.isEmpty {
                    Text(quickClean.status)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(hex: 0x67E8F9))
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity)
            Spacer()

            // 底部：开始扫描 CTA
            Button {
                appViewModel.page = .systemClean
            } label: {
                Text("开始扫描")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 12))
                    .shadow(color: Color(hex: 0x22D3EE).opacity(0.35), radius: 12, y: 4)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 20)
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .frame(width: 300)
        .background(Theme.panelGradient)
    }

    // MARK: - 右侧内容区

    @ViewBuilder
    private var contentPane: some View {
        if let page = appViewModel.page {
            pageDetail(page)
        } else {
            homeGrid
        }
    }

    /// 首页：模块卡片网格
    private var homeGrid: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("清理中心")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                    Text("选择一个模块开始 · 所有清理项均可还原")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                DiskUsageStrip()
            }
            .padding(.horizontal, 26)
            .padding(.top, 22)
            .padding(.bottom, 16)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 16) {
                ForEach(Page.allCases, id: \.self) { page in
                    ModuleCard(page: page) { appViewModel.page = page }
                }
                settingsCard
            }
            .padding(.horizontal, 26)

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Text("MacClean · 安静、轻量、安全")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.trailing, 26)
                    .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// 设置卡片（打开系统设置窗口）
    private var settingsCard: some View {
        Button {
            if let window = NSApp.windows.first(where: { $0.title == "设置" || $0.identifier?.rawValue.contains("settings") == true }) {
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
            } else {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color.white.opacity(0.14))
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text("设置")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("白名单、危险项解锁、保留天数")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(16)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.cardStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    /// 二级页面容器（统一头部 + 返回）
    @ViewBuilder
    private func pageDetail(_ page: Page) -> some View {
        VStack(spacing: 0) {
            PageHeader(page: page) { appViewModel.page = nil }
            Rectangle().fill(Theme.divider).frame(height: 1)
            Group {
                switch page {
                case .systemClean: SystemCleanView()
                case .aiCache: AICacheView()
                case .uninstall: UninstallView()
                case .largeFiles: LargeFilesView()
                case .duplicates: DuplicatesView()
                case .images: ImagesView()
                case .restoreBin: RestoreBinView()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
    }
}

/// 磁盘用量条（首页右上角）
struct DiskUsageStrip: View {
    @State private var disk = DiskOverview(totalCapacityBytes: 0, freeBytes: 0)

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text("可用 \(ByteSize.humanReadable(disk.freeBytes)) / 共 \(ByteSize.humanReadable(disk.totalCapacityBytes))")
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule()
                        .fill(Theme.accentGradient)
                        .frame(width: geo.size.width * disk.usedRatio)
                }
            }
            .frame(width: 190, height: 5)
        }
        .onAppear { disk = DiskOverviewService.load() }
    }
}

/// 快速清理动作（侧栏"轻量清理"按钮共用状态）
@MainActor
@Observable
final class QuickCleanState {
    var isRunning = false
    var status = ""

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        status = ""
        let restoreBin = RestoreBin()
        await restoreBin.loadManifest()
        let service = SystemCleanService(restoreBin: restoreBin)
        let scanResult = await service.scan(includeReview: false)
        let safeItems = scanResult.items.filter { $0.safety == .safe }
        guard !safeItems.isEmpty else {
            status = "很干净，没有可清理项 ✨"
            isRunning = false
            return
        }
        let result = await service.clean(items: safeItems)
        status = "已释放 \(ByteSize.humanReadable(result.freedBytes))"
        isRunning = false
        MacLog.app.infoPub("[侧栏] 轻量清理完成：\(result.movedCount) 项")
    }
}
