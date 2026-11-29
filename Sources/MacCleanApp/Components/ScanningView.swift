/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 扫描进行中视图 —— 参照设计稿：旋转六边形进度徽标 + 大标题说明，
 *               bullet 状态行列表（最新一行高亮胶囊，如"已定位 N 个可清理目录"）。
 *               各模块扫描页共用；statusLines 由 ViewModel 通过进度回调持续追加（保留最近 8 条）。
 */

import SwiftUI

/// 扫描进行中视图
struct ScanningView: View {
    /// 状态行（时间顺序，最新在最后）
    let statusLines: [String]
    /// 附加说明（显示在大标题下方）
    var caption: String? = nil
    /// 旋转动画状态
    @State private var isAnimating = false

    var body: some View {
        VStack(spacing: 20) {
            // 头部：旋转六边形 + 标题
            HStack(spacing: 18) {
                ZStack {
                    Image(systemName: "hexagon")
                        .font(.system(size: 58, weight: .bold))
                        .foregroundStyle(Theme.accentGradient)
                        .rotationEffect(.degrees(isAnimating ? 360 : 0))
                        .animation(.linear(duration: 6).repeatForever(autoreverses: false), value: isAnimating)
                    Image(systemName: "hexagon.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 72, height: 72)

                VStack(alignment: .leading, spacing: 5) {
                    Text("正在扫描…")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                    if let caption {
                        Text(caption)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
            }

            // 状态行列表（终端滚动，最新一行高亮胶囊）
            VStack(spacing: 4) {
                if statusLines.isEmpty {
                    statusRow("正在准备…", isLatest: true)
                } else {
                    ForEach(Array(statusLines.enumerated()), id: \.offset) { index, line in
                        statusRow(line, isLatest: index == statusLines.count - 1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.cardStroke, lineWidth: 1))
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { isAnimating = true }
    }

    /// 单条状态行（bullet 圆点；最新一行蓝底高亮）
    private func statusRow(_ line: String, isLatest: Bool) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(isLatest ? Color(hex: 0x22D3EE) : Theme.textTertiary)
                .frame(width: 6, height: 6)
            Text(line)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(isLatest ? .white : Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            isLatest ? Color(hex: 0x3B82F6).opacity(0.28) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8)
        )
    }
}
