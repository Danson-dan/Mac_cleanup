/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 清理项详情面板 —— 扫描结果点击任意行弹出：
 *               展示名称/完整路径（可复制）/大小/类型/修改时间/安全等级/备注，
 *               支持「在 Finder 中显示」与「用默认应用打开」。
 *               边界处理：路径已不存在时 Finder 定位降级为打开父目录并提示。
 */

import SwiftUI
import AppKit
import MacCleanCore

/// 在 Finder 中显示文件（选中态）
enum FinderReveal {
    static func reveal(_ url: URL) {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            // 边界情况：文件已不在（恢复区还原后原路径等），降级打开父目录
            let parent = url.deletingLastPathComponent()
            if fm.fileExists(atPath: parent.path) {
                NSWorkspace.shared.activateFileViewerSelecting([parent])
            }
        }
    }
}

/// 结果行右侧操作按钮（在 Finder 中显示 / 查看详情）
struct RowActionButton: View {
    let systemName: String
    let helpText: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 22, height: 22)
                .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

/// 清理项详情面板
struct CleanItemDetailSheet: View {
    let item: CleanItem
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 标题行
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Theme.cardFill)
                    Image(systemName: item.isDirectory ? "folder.fill" : "doc.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.tint(for: .systemClean))
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.displayName)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 8) {
                        SafetyBadge(safety: item.safety)
                        Text(ByteSize.humanReadable(item.sizeBytes))
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                        if item.isDirectory { Text("目录").font(.caption).foregroundStyle(Theme.textTertiary) }
                    }
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }

            Divider().overlay(Theme.divider)

            // 属性列表
            VStack(alignment: .leading, spacing: 10) {
                detailRow(label: "完整路径", value: item.path.path, monospace: true, copyable: true)
                if let modified = item.modifiedAt {
                    detailRow(label: "修改时间", value: modified.formatted(date: .abbreviated, time: .shortened))
                }
                if let note = item.note, !note.isEmpty {
                    detailRow(label: "说明", value: note)
                }
                if item.requiresPrivilege {
                    detailRow(label: "权限", value: "需要管理员授权（系统域路径）")
                }
                if item.isICloudPlaceholder {
                    detailRow(label: "状态", value: "iCloud 占位文件（内容未下载，不可清理）")
                }
            }

            Spacer(minLength: 0)

            // 操作按钮
            HStack(spacing: 10) {
                Button {
                    FinderReveal.reveal(item.path)
                } label: {
                    Label("在 Finder 中显示", systemImage: "folder")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)

                Button {
                    NSWorkspace.shared.open(item.path)
                } label: {
                    Label("用默认应用打开", systemImage: "arrow.up.forward.app")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(item.isDirectory)
            }
        }
        .padding(20)
        .frame(width: 520, height: 320)
        .background(Color(hex: 0x111A2C), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.cardStroke, lineWidth: 1))
    }

    /// 属性行（可复制）
    private func detailRow(label: String, value: String, monospace: Bool = false, copyable: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 60, alignment: .trailing)
            Text(value)
                .font(monospace ? .system(size: 11.5, design: .monospaced) : .system(size: 12.5))
                .foregroundStyle(.white.opacity(0.9))
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
            if copyable {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(value, forType: .string)
                    copied = true
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11))
                        .foregroundStyle(copied ? .green : Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .help("复制路径")
            }
        }
    }
}
