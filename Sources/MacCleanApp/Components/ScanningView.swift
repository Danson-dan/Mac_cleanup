/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 扫描进行中视图 —— 进度指示 + 滚动滚动的状态行（终端风格，最新行在最下）。
 *               各模块扫描页共用；statusLines 由 ViewModel 通过进度回调持续追加（保留最近 8 条）。
 */

import SwiftUI

/// 扫描进行中视图
struct ScanningView: View {
    /// 状态行（时间顺序，最新在最后）
    let statusLines: [String]
    /// 附加说明（如"阈值 ≥ 100MB"）
    var caption: String? = nil

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.regular)
                Text("正在扫描…")
                    .font(.headline)
                Spacer()
            }

            // 状态滚动区（终端风格）
            VStack(alignment: .leading, spacing: 3) {
                if statusLines.isEmpty {
                    Text("正在准备…")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                } else {
                    ForEach(Array(statusLines.enumerated()), id: \.offset) { index, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(index == statusLines.count - 1 ? .primary : .secondary)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))

            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
