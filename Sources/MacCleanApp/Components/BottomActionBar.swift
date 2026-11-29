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
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 11))
            }
            .buttonStyle(.plain)
            .disabled(isScanning)

            Spacer()

            Button {
                onClean()
            } label: {
                Text(cleanTitle)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 26)
                    .padding(.vertical, 11)
                    .background(
                        isEnabled ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.cardFill),
                        in: RoundedRectangle(cornerRadius: 12)
                    )
                    .shadow(color: isEnabled ? Color(hex: 0x22D3EE).opacity(0.35) : .clear, radius: 10, y: 3)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(Theme.bg.opacity(0.9))
    }
}
