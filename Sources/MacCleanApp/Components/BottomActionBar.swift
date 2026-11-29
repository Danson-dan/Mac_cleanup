/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 二级页面统一底部操作栏 —— 左"重新扫描" + 右渐变「清理选中项」CTA（对齐设计稿）。
 *               禁用态自动降级为玻璃填充、无阴影。
 */

import SwiftUI

/// 底部操作栏（各扫描页共用）
struct BottomActionBar: View {
    /// 重新扫描动作
    let reScan: () -> Void
    /// 是否正在扫描（禁用重扫按钮）
    var isScanning: Bool = false
    /// 是否初始态（左侧按钮显示"开始扫描"）
    var isIdle: Bool = false
    /// 清理按钮是否可用
    let isEnabled: Bool
    /// 清理动作
    let onClean: () -> Void
    /// 清理按钮文案
    var cleanTitle: String = "清理选中项"

    var body: some View {
        HStack {
            Button {
                reScan()
            } label: {
                Label(isIdle ? "开始扫描" : "重新扫描", systemImage: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(isScanning)

            Spacer()

            Button {
                onClean()
            } label: {
                Text(cleanTitle)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(
                        isEnabled ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.cardFill),
                        in: RoundedRectangle(cornerRadius: 12)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(.white.opacity(isEnabled ? 0.85 : 0.15), lineWidth: 1.5)
                    )
                    .shadow(color: isEnabled ? Color(hex: 0x22D3EE).opacity(0.55) : .clear, radius: 16, y: 4)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(Theme.bg.opacity(0.9))
    }
}
