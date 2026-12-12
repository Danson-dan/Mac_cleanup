/**
 * @Author: Danson zheng
 * @Date: 2026-12-12
 * @Description: 一键全扫描 —— CleanUp 风格「一次扫描 → 识别冗余 → 去清理」三步动线的入口：
 *               并发跑「系统垃圾 + AI 缓存 + 大文件」三个模块，汇总成一份报告（总可回收 + 分模块 + 大文件 Top）。
 *               报告只读不清理（避免跨模块清理的复杂与风险），用户点「去清理」跳对应模块处理。
 *               注意：扫描只读、不改动文件；三个扫描并发执行，进度实时滚动。
 */

import SwiftUI
import MacCleanCore
import MacCleanServices
import AgentRegistryKit
import RestoreKit

/// 一键全扫描报告（sheet 内容）
struct FullScanReportView: View {

    /// 共享状态（由 MainView 持有，供跳转清理模块用）
    @Bindable var state: FullScanState
    /// 关闭回调
    var onClose: () -> Void
    /// 跳转到指定模块（报告只读，清理在各模块进行）
    var onGoClean: (Page) -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.divider)
            content
        }
        .frame(width: 560, height: 480)
        .background(Theme.bg)
        .preferredColorScheme(.dark)
    }

    // MARK: - 头部

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Image(systemName: "hexagon")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.accentGradient)
                Image(systemName: "hexagon.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text("一键扫描报告")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Text(state.phase == .done ? "扫描完成 · 耗时 \(String(format: "%.1f", state.elapsed)) 秒" : "正在并发扫描系统垃圾 / AI 缓存 / 大文件…")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    // MARK: - 内容（扫描中 / 报告）

    @ViewBuilder
    private var content: some View {
        if state.phase == .scanning {
            ScanningView(statusLines: state.progressLines, caption: "并发扫描中，只读不改动文件")
        } else if state.phase == .done {
            report
        } else {
            // idle：理论上 sheet 打开即开始扫描，此态兜底
            VStack { Spacer(); Text("点击「一键扫描」开始").foregroundStyle(Theme.textSecondary); Spacer() }
        }
    }

    // MARK: - 报告主体

    private var report: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 总可回收（系统垃圾 + AI 缓存可直接清理；大文件供人工甄别）
            VStack(alignment: .leading, spacing: 4) {
                Text("可立即回收")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                Text(ByteSize.humanReadable(state.reclaimableBytes))
                    .font(.system(size: 34, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Color(hex: 0x67E8F9))
                Text("另有 \(state.largeItems.count) 个大文件（\(ByteSize.humanReadable(state.largeTotal))）供人工甄别")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
            }

            // 分模块卡片
            HStack(spacing: 12) {
                moduleCard(icon: "sparkles", title: "系统垃圾", count: state.systemItems.count, bytes: state.systemTotal, tint: Theme.tint(for: .systemClean)) {
                    onGoClean(.systemClean)
                }
                moduleCard(icon: "cpu", title: "AI 缓存", count: state.aiResults.count, bytes: state.aiTotal, tint: Theme.tint(for: .aiCache)) {
                    onGoClean(.aiCache)
                }
                moduleCard(icon: "doc", title: "大文件", count: state.largeItems.count, bytes: state.largeTotal, tint: Theme.tint(for: .largeFiles)) {
                    onGoClean(.largeFiles)
                }
            }

            // 大文件 Top 5
            if !state.largeItems.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("大文件 Top \(min(5, state.largeItems.count))")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    ForEach(state.largeItems.prefix(5)) { item in
                        HStack(spacing: 10) {
                            Image(systemName: "doc")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textTertiary)
                            Text(item.displayName)
                                .font(.system(size: 12.5))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(.white)
                            Spacer()
                            Text(ByteSize.humanReadable(item.sizeBytes))
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                        }
                    }
                }
                .padding(14)
                .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 12))
            }

            Spacer()

            // 底部提示
            HStack {
                Text("报告只读 · 点击上方模块卡片跳转对应页清理")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Button {
                    onClose()
                } label: {
                    Text("完成")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 8)
                        .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// 分模块统计卡片（可点击跳转）
    private func moduleCard(icon: String, title: String, count: Int, bytes: Int64, tint: Color, onGo: @escaping () -> Void) -> some View {
        Button {
            onGo()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundStyle(tint)
                Text("\(count) 项")
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(ByteSize.humanReadable(bytes))
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.cardStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// 一键全扫描状态（编排三个并发扫描并聚合）
@Observable
@MainActor
final class FullScanState {

    enum Phase: Equatable {
        case idle, scanning, done
    }

    var phase: Phase = .idle
    var progressLines: [String] = []
    var elapsed: Double = 0

    // 各模块结果
    var systemItems: [CleanItem] = []
    var systemTotal: Int64 = 0
    var aiResults: [AgentScanResult] = []
    var aiTotal: Int64 = 0
    var largeItems: [CleanItem] = []
    var largeTotal: Int64 = 0

    /// 可立即回收（系统垃圾 + AI 缓存，均为安全级/可还原）
    var reclaimableBytes: Int64 { systemTotal + aiTotal }

    /// 追加进度行（保留最近 8 条）
    func appendProgress(_ line: String) {
        progressLines.append(line)
        if progressLines.count > 8 {
            progressLines.removeFirst(progressLines.count - 8)
        }
    }

    /// 生成线程安全的进度回调（切回主线程更新 UI）
    private func makeProgressCallback() -> @Sendable (String) -> Void {
        { [weak self] line in
            Task { @MainActor [weak self] in
                self?.appendProgress(line)
            }
        }
    }

    /// 并发执行三个模块扫描并聚合结果
    func run(restoreBin: RestoreBin) async {
        guard phase != .scanning else { return }
        phase = .scanning
        progressLines = ["[启动] 并发扫描系统垃圾 / AI 缓存 / 大文件…"]
        let startTime = Date()
        let progress = makeProgressCallback()

        // 三个扫描并发（只读，互不干扰；共享恢复区仅用于后续清理）
        async let systemResult = SystemCleanService(restoreBin: restoreBin).scan(includeReview: true, onProgress: progress)
        async let aiResult = AICacheService(restoreBin: restoreBin).scan(onProgress: progress)
        async let largeResult = LargeFileService.scan(minFileSize: 100 * 1024 * 1024, onProgress: progress)

        let (sys, ai, large) = await (systemResult, aiResult, largeResult)

        systemItems = sys.items
        systemTotal = sys.totalBytes
        aiResults = ai
        aiTotal = ai.reduce(0) { $0 + $1.sizeBytes }
        largeItems = large.items
        largeTotal = large.items.reduce(0) { $0 + $1.sizeBytes }
        elapsed = Date().timeIntervalSince(startTime)
        phase = .done
        MacLog.app.infoPub("[一键扫描] 完成：系统 \(ByteSize.humanReadable(systemTotal)) + AI \(ByteSize.humanReadable(aiTotal)) + 大文件 \(largeItems.count) 项，耗时 \(String(format: "%.1f", elapsed)) 秒")
    }

    /// 重置（重新扫描前清空）
    func reset() {
        phase = .idle
        progressLines = []
        systemItems = []
        systemTotal = 0
        aiResults = []
        aiTotal = 0
        largeItems = []
        largeTotal = 0
        elapsed = 0
    }
}
