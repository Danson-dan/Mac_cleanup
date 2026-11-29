/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 概览仪表盘 —— 磁盘环形图 + 各模块入口卡片 + 快速估算系统垃圾。
 */

import SwiftUI
import MacClearCore
import MacClearServices
import RestoreKit

struct DashboardView: View {

    /// 环境中的根 VM（用于页面跳转）
    @Environment(AppViewModel.self) private var appViewModel
    /// 本页 VM
    @State private var viewModel = DashboardViewModel()

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                ringSection
                estimateBanner
                moduleCards
            }
            .padding(24)
        }
        .navigationTitle("概览")
        .task { viewModel.refreshDisk() }
    }

    /// 磁盘环形图
    private var ringSection: some View {
        HStack {
            Spacer()
            DiskRingView(
                usedRatio: viewModel.disk.usedRatio,
                titleText: "已用 \(Int(viewModel.disk.usedRatio * 100))%",
                detailText: "可用 \(ByteSize.humanReadable(viewModel.disk.freeBytes)) / 总 \(ByteSize.humanReadable(viewModel.disk.totalCapacityBytes))"
            )
            Spacer()
        }
        .padding(.vertical, 8)
    }

    /// 系统垃圾快速估算横幅
    private var estimateBanner: some View {
        HStack {
            switch viewModel.estimatePhase {
            case .idle:
                Text("快速估算一下系统垃圾能释放多少空间？")
                    .foregroundStyle(.secondary)
                Button("开始估算") { viewModel.quickEstimate() }
                    .buttonStyle(.borderedProminent)
            case .running:
                ProgressView()
                    .controlSize(.small)
                Text("正在扫描…")
                    .foregroundStyle(.secondary)
            case .done:
                Label("系统垃圾约可回收 \(ByteSize.humanReadable(viewModel.estimateBytes))", systemImage: "sparkles")
                    .font(.headline)
                Button("重新估算") { viewModel.quickEstimate() }
                    .buttonStyle(.bordered)
                Spacer()
                Button("去清理") { appViewModel.page = .systemClean }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    /// 模块入口卡片
    private var moduleCards: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
            StatCard(
                icon: Page.systemClean.symbolName, title: Page.systemClean.rawValue,
                value: viewModel.estimatePhase == .done ? ByteSize.humanReadable(viewModel.estimateBytes) : "待估算",
                caption: Page.systemClean.subtitle
            ) { appViewModel.page = .systemClean }

            StatCard(
                icon: Page.aiCache.symbolName, title: Page.aiCache.rawValue,
                value: "M2 开发中", caption: Page.aiCache.subtitle
            ) { appViewModel.page = .aiCache }

            StatCard(
                icon: Page.uninstall.symbolName, title: Page.uninstall.rawValue,
                value: "M1 开发中", caption: Page.uninstall.subtitle
            ) { appViewModel.page = .uninstall }

            StatCard(
                icon: Page.restoreBin.symbolName, title: Page.restoreBin.rawValue,
                value: ByteSize.humanReadable(viewModel.restoreBinBytes),
                caption: "已删除内容可还原"
            ) { appViewModel.page = .restoreBin }
        }
    }
}

/// 概览页视图模型
@Observable
@MainActor
final class DashboardViewModel {

    /// 估算流程状态
    enum EstimatePhase: Equatable {
        case idle, running, done
    }

    var disk = DiskOverview(totalCapacityBytes: 0, freeBytes: 0)
    var estimatePhase: EstimatePhase = .idle
    var estimateBytes: Int64 = 0
    var restoreBinBytes: Int64 = 0

    /// 刷新磁盘信息与恢复区占用
    func refreshDisk() {
        disk = DiskOverviewService.load()
        Task {
            let bin = RestoreBin()
            await bin.loadManifest()
            restoreBinBytes = await bin.totalSizeBytes()
        }
    }

    /// 快速估算 safe 级系统垃圾
    func quickEstimate() {
        guard estimatePhase != .running else { return }
        estimatePhase = .running
        Task {
            let service = SystemCleanService(restoreBin: RestoreBin())
            let result = await service.scan(includeReview: false)
            estimateBytes = result.items.reduce(Int64(0)) { $0 + $1.sizeBytes }
            estimatePhase = .done
            MacLog.app.infoPub("[概览] 快速估算完成：\(ByteSize.humanReadable(estimateBytes))")
        }
    }
}
