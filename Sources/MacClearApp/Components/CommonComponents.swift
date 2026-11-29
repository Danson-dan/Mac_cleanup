/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 通用 UI 组件 —— 安全等级徽章、磁盘环形图、统计卡片。
 */

import SwiftUI
import MacClearCore

/// 安全等级徽章（✅安全 / ⚠️需确认 / 🔒危险）
struct SafetyBadge: View {
    let safety: SafetyLevel

    private var color: Color {
        switch safety {
        case .safe: return .green
        case .review: return .orange
        case .danger: return .red
        }
    }

    var body: some View {
        Label(safety.title, systemImage: safety.symbolName)
            .font(.caption2.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }
}

/// 磁盘用量环形图
struct DiskRingView: View {
    /// 已用占比（0~1）
    let usedRatio: Double
    /// 总容量与可用容量的展示文本
    let titleText: String
    let detailText: String

    var body: some View {
        ZStack {
            Circle()
                .stroke(.quaternary, lineWidth: 16)
            Circle()
                .trim(from: 0, to: usedRatio)
                .stroke(usedRatio > 0.9 ? Color.red : Color.accentColor, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 4) {
                Text(titleText)
                    .font(.title3.bold())
                    .monospacedDigit()
                Text(detailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 170, height: 170)
        .animation(.easeInOut, value: usedRatio)
    }
}

/// 统计卡片（概览页模块入口）
struct StatCard: View {
    let icon: String
    let title: String
    let value: String
    let caption: String
    let action: (() -> Void)?

    var body: some View {
        Button {
            action?()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 38)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(value)
                        .font(.title3.bold())
                        .monospacedDigit()
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}
