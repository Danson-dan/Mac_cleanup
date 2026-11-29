/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 通用 UI 组件 —— 安全等级徽章（✅安全 / ⚠️需确认 / 🔒危险）。
 */

import SwiftUI
import MacCleanCore

/// 安全等级徽章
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
