/**
 * @Author: Danson zheng
 * @Date: 2026-12-11
 * @Description: 空间分析页 —— CleanUp 风格的磁盘占用可视化：
 *               顶部大数字（磁盘已用/总容量 + 用量条）+ 分类占比条与图例（视频/音频/图片/文档/压缩包/开发/应用/其他），
 *               下方可钻取的体积树列表（面包屑返回 + 子项按体积降序 + 占比迷你条），逐级定位占空间的大目录/大文件。
 *               注意：进入页面不自动扫描（UX 硬约束），只在点击「开始分析」后运行；只读分析，不提供清理动作。
 */

import SwiftUI
import MacCleanCore
import MacCleanServices

struct SpaceAnalysisView: View {

    @State private var viewModel = SpaceAnalysisViewModel()

    var body: some View {
        VStack(spacing: 0) {
            overviewHeader
            ScopePicker(enabledPaths: $viewModel.enabledScopePaths)
            Divider().overlay(Theme.divider)
            content
        }
        .safeAreaInset(edge: .bottom) {
            bottomBar
        }
    }

    // MARK: - 顶部概览头（大数字 + 用量条 + 分类占比）

    private var overviewHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 26) {
                // 磁盘用量大数字
                VStack(alignment: .leading, spacing: 4) {
                    Text("磁盘已用")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                    Text(ByteSize.humanReadable(viewModel.usedBytes))
                        .font(.system(size: 30, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text("可用 \(ByteSize.humanReadable(viewModel.freeBytes)) / 共 \(ByteSize.humanReadable(viewModel.totalBytes))")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                }

                // 扫描范围内可见体积
                VStack(alignment: .leading, spacing: 4) {
                    Text("扫描范围可见")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                    Text(ByteSize.humanReadable(viewModel.scannedBytes))
                        .font(.system(size: 22, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color(hex: 0x67E8F9))
                    Text("遍历 \(viewModel.pathCount) 个路径")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                }

                Spacer()
            }

            // 磁盘用量条
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule()
                        .fill(Theme.accentGradient)
                        .frame(width: geo.size.width * viewModel.usedRatio)
                }
            }
            .frame(height: 8)

            // 分类占比条 + 图例（有扫描结果时显示）
            if !viewModel.categoryStats.isEmpty {
                categoryBar
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 16)
        .padding(.bottom, 14)
    }

    /// 分类占比堆叠条
    private var categoryBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(viewModel.categoryStats) { stat in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color(hex: stat.category.colorHex))
                            .frame(width: max(geo.size.width * viewModel.ratio(of: stat), stat.bytes > 0 ? 3 : 0))
                    }
                }
            }
            .frame(height: 14)

            // 图例
            FlowLegend(stats: viewModel.categoryStats, total: viewModel.scannedBytes)
        }
    }

    // MARK: - 主体内容（三态）

    @ViewBuilder
    private var content: some View {
        switch viewModel.phase {
        case .scanning:
            ScanningView(statusLines: viewModel.progressLines, caption: "元数据级遍历，自动跳过符号链接与 iCloud 占位")
        case .ready:
            drillDownList
        default:
            // idle：中央开始分析
            VStack(spacing: 12) {
                Image(systemName: "chart.pie.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.textTertiary)
                Text("分析所选目录的空间占用")
                    .foregroundStyle(Theme.textSecondary)
                Button {
                    Task { await viewModel.startScan() }
                } label: {
                    Text("开始分析")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 30)
                        .padding(.vertical, 11)
                        .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                Text("顶部大数字看全局 · 分类占比看类型 · 列表逐级钻取定位大目录")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - 钻取列表

    private var drillDownList: some View {
        VStack(spacing: 0) {
            breadcrumbBar
            Divider().overlay(Theme.divider)
            let currentChildren = viewModel.currentChildren
            if currentChildren.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "folder")
                        .font(.system(size: 36))
                        .foregroundStyle(Theme.textTertiary)
                    Text("该目录下没有可显示的子项")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(currentChildren) { node in
                        SpaceNodeRow(
                            node: node,
                            parentBytes: max(viewModel.currentNodeBytes, 1)
                        )
                        .onTapGesture {
                            if node.isDirectory { viewModel.push(node) }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    /// 面包屑导航（逐级返回）
    private var breadcrumbBar: some View {
        HStack(spacing: 8) {
            Button {
                viewModel.popToRoot()
            } label: {
                Label("根目录", systemImage: "house")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(viewModel.canPop ? Theme.textSecondary : .white)
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.canPop)

            ForEach(Array(viewModel.breadcrumb.enumerated()), id: \.offset) { index, node in
                Image(systemName: "chevron.right")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textTertiary)
                let isLast = index == viewModel.breadcrumb.count - 1
                Button {
                    viewModel.pop(to: index)
                } label: {
                    Text(node.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isLast ? .white : Theme.textSecondary)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .disabled(isLast)
            }
            Spacer()
            Text(ByteSize.humanReadable(viewModel.currentNodeBytes))
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color(hex: 0x67E8F9))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
    }

    // MARK: - 底部操作栏（只读分析：仅重新扫描）

    private var bottomBar: some View {
        HStack {
            Text("空间分析为只读视图，不改动任何文件 · 需清理请前往对应模块")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
            Spacer()
            Button {
                Task { await viewModel.startScan() }
            } label: {
                HStack(spacing: 6) {
                    if viewModel.phase == .scanning {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    Text(viewModel.phase == .scanning ? "分析中…" : (viewModel.phase == .idle ? "开始分析" : "重新分析"))
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: 160, minHeight: 40)
                .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(viewModel.phase == .scanning)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(Theme.cardFill)
    }
}

// MARK: - 空间节点行

struct SpaceNodeRow: View {
    let node: SpaceNode
    let parentBytes: Int64

    /// 占父级的比例（0~1）
    private var ratio: Double {
        guard parentBytes > 0 else { return 0 }
        return Double(node.bytes) / Double(parentBytes)
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: node.isDirectory ? "folder.fill" : "doc")
                .font(.system(size: 16))
                .foregroundStyle(node.isDirectory ? Color(hex: 0x60A5FA) : Theme.textSecondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 5) {
                Text(node.name.isEmpty ? "/" : node.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.white)
                // 占比迷你条
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule()
                            .fill(node.isDirectory ? Color(hex: 0x60A5FA).opacity(0.85) : Color(hex: 0x67E8F9).opacity(0.8))
                            .frame(width: max(geo.size.width * ratio, 2))
                    }
                }
                .frame(height: 4)
            }

            Spacer()

            Text("\(Int(ratio * 100))%")
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
                .frame(minWidth: 38, alignment: .trailing)

            Text(ByteSize.humanReadable(node.bytes))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(minWidth: 80, alignment: .trailing)

            if node.isDirectory {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            } else {
                Color.clear.frame(width: 11)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

// MARK: - 分类图例（自动换行）

struct FlowLegend: View {
    let stats: [SpaceCategoryStat]
    let total: Int64

    var body: some View {
        // 简单双列网格图例，避免引入额外布局依赖
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(stats) { stat in
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(hex: stat.category.colorHex))
                        .frame(width: 8, height: 8)
                    Text(stat.category.rawValue)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 0)
                    Text(ByteSize.humanReadable(stat.bytes))
                        .font(.system(size: 11.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
            }
        }
    }
}

// MARK: - 视图模型

@Observable
@MainActor
final class SpaceAnalysisViewModel {

    enum Phase: Equatable {
        case idle, scanning, ready
    }

    var phase: Phase = .idle
    var result: SpaceAnalysisResult?
    /// 已启用的扫描范围（默认常用目录）
    var enabledScopePaths: Set<String> = Set(ScanScopes.all().map { $0.path })
    /// 钻取面包屑（空 = 顶层根列表）
    var breadcrumb: [SpaceNode] = []
    /// 扫描进度行
    var progressLines: [String] = []

    // MARK: 派生数据

    var usedBytes: Int64 { result?.usedBytes ?? 0 }
    var freeBytes: Int64 { result?.freeBytes ?? 0 }
    var totalBytes: Int64 { result?.totalCapacityBytes ?? 0 }
    var usedRatio: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(usedBytes) / Double(totalBytes)
    }
    var pathCount: Int { result?.pathsScanned ?? 0 }

    /// 扫描范围内可见体积（各根子树合计）
    var scannedBytes: Int64 {
        guard let result else { return 0 }
        var total: Int64 = 0
        for root in result.roots { total += root.bytes }
        return total
    }

    var categoryStats: [SpaceCategoryStat] { result?.categoryStats ?? [] }

    /// 单个分类占扫描可见体积的比例
    func ratio(of stat: SpaceCategoryStat) -> Double {
        guard scannedBytes > 0 else { return 0 }
        return Double(stat.bytes) / Double(scannedBytes)
    }

    /// 当前层级子项（面包屑末节点的 children，或顶层根）
    var currentChildren: [SpaceNode] {
        if let last = breadcrumb.last {
            return last.children
        }
        // 顶层：把多个根包一层虚拟展示（直接返回 roots）
        return result?.roots ?? []
    }

    /// 当前层级体积（用于子项占比计算）
    var currentNodeBytes: Int64 {
        if let last = breadcrumb.last {
            return last.bytes
        }
        return scannedBytes
    }

    var canPop: Bool { !breadcrumb.isEmpty }

    // MARK: 动作

    /// 追加进度行（保留最近 8 条）
    func appendProgress(_ line: String) {
        progressLines.append(line)
        if progressLines.count > 8 {
            progressLines.removeFirst(progressLines.count - 8)
        }
    }

    /// 开始扫描（生成线程安全回调，切回主线程更新 UI）
    func startScan() async {
        phase = .scanning
        breadcrumb = []
        progressLines = ["[启动] 开始空间分析…"]
        var paths = Array(enabledScopePaths)
        // 边界：范围被清空时回退到默认目录，避免空扫
        if paths.isEmpty {
            paths = ScanScopes.defaults.map { $0.path }
        }
        let result = await SpaceAnalysisService.analyze(rootPaths: paths) { [weak self] line in
            Task { @MainActor [weak self] in
                self?.appendProgress(line)
            }
        }
        self.result = result
        self.breadcrumb = []
        self.phase = .ready
        MacLog.app.infoPub("[空间分析] 分析完成，可见 \(ByteSize.humanReadable(self.scannedBytes))")
    }

    /// 钻取进目录
    func push(_ node: SpaceNode) {
        guard node.isDirectory else { return }
        breadcrumb.append(node)
    }

    /// 返回上一级
    func popToRoot() {
        breadcrumb.removeAll()
    }

    /// 返回到指定层级
    func pop(to index: Int) {
        guard index >= 0, index < breadcrumb.count else { return }
        breadcrumb.removeSubrange((index + 1)...)
    }
}
