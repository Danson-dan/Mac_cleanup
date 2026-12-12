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
    /// 一键全扫描状态（并发系统垃圾/AI缓存/大文件 + 汇总报告）
    @State private var fullScan = FullScanState()
    /// 一键扫描报告 sheet 开关
    @State private var showFullScanReport = false

    var body: some View {
        @Bindable var appViewModel = appViewModel

        HStack(spacing: 0) {
            sidePanel
            contentPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
        .overlay(alignment: .top) {
            if WinterEffectsController.shared.enabled {
                SnowCapView()
            }
        }
        .sheet(isPresented: $showFullScanReport) {
            FullScanReportView(
                state: fullScan,
                onClose: { showFullScanReport = false },
                onGoClean: { page in
                    showFullScanReport = false
                    appViewModel.page = page
                }
            )
        }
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
                Text("轻装上阵，焕然一新")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                Text("AI 缓存 · 系统垃圾 · 应用残留，一次清干净")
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

            // 底部：版本标语 + 署名（居中两行）
            VStack(spacing: 4) {
                Text("MacClean v0.2.0 · 安静、轻量、安全")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                Text("By Danson_zheng")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 18)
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
                // 一键全扫描（CleanUp 三步动线入口：一次扫描→识别冗余→去清理）
                Button {
                    fullScan.reset()
                    showFullScanReport = true
                    Task { await fullScan.run(restoreBin: appViewModel.restoreBin) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 13, weight: .semibold))
                        Text("一键扫描")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .help("一次扫描系统垃圾 / AI 缓存 / 大文件，汇总成报告")
                // 设置齿轮（右上角，SettingsLink 打开设置窗口）
                SettingsLink {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 32, height: 32)
                        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .help("设置")
                SystemStatsStrip()
                DiskUsageStrip()
            }
            .padding(.horizontal, 26)
            .padding(.top, 22)
            .padding(.bottom, 16)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 16) {
                ForEach(Page.allCases, id: \.self) { page in
                    ModuleCard(page: page) { appViewModel.page = page }
                }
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
                case .spaceAnalysis: SpaceAnalysisView()
                case .duplicates: DuplicatesView()
                case .images: ImagesView()
                case .launchItems: LaunchItemsView()
                case .restoreBin: RestoreBinView()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
    }
}

/// 系统信息条（CPU/内存/温度/风扇，2 秒刷新）
struct SystemStatsStrip: View {
    /// 监控服务实例（持有 CPU tick 缓存与 SMC 连接）
    @State private var monitor = SystemMonitorService()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            let stats = monitor.sample()
            HStack(spacing: 14) {
                stat(icon: "cpu.fill", label: "CPU", value: "\(Int(stats.cpuUsage * 100))%", tint: .white)
                stat(icon: "memorychip.fill", label: "内存", value: "\(Int(stats.memoryUsage * 100))%", tint: .white)
                stat(icon: "thermometer.medium", label: "温度", value: stats.cpuTemp.map { "\(Int($0))°C" } ?? "--", tint: tempColor(stats.cpuTemp))
                stat(icon: "fan.desk", label: "风扇", value: stats.fanRPM.map { "\($0) RPM" } ?? "--", tint: .white)
            }
        }
    }

    /// 温度颜色（>80℃ 红，>65℃ 橙；SMC 数值读取需特权，v0.4 特权 helper 接入真实数值）
    private func tempColor(_ temp: Double?) -> Color {
        guard let temp else { return .white }
        if temp > 80 { return .red }
        if temp > 65 { return .orange }
        return .white
    }

    private func stat(icon: String, label: String, value: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(tint.opacity(0.8))
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .help(label)
        }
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
