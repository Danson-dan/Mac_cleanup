/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 扫描范围选择器 —— 一行目录 chips（多选切换）+「＋目录」按钮（系统面板添加自定义目录）。
 *               供重复文件/图片管理等页共用；缩小扫描范围可显著提速并降低资源占用。
 */

import SwiftUI
import AppKit
import MacCleanServices
import MacCleanCore

/// 扫描范围选择器
struct ScopePicker: View {
    /// 已启用的范围路径集合（受控绑定）
    @Binding var enabledPaths: Set<String>
    /// 刷新外部数据源（添加/移除自定义目录后由父级刷新）
    var onChanged: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Text("扫描范围")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.textTertiary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ScanScopes.all()) { scope in
                        scopeChip(scope)
                    }
                    addChip
                }
            }

            Spacer()
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 8)
    }

    /// 范围 chip（选中高亮；自定义目录带 × 可移除）
    private func scopeChip(_ scope: ScanScope) -> some View {
        let isSelected = enabledPaths.contains(scope.path)
        return HStack(spacing: 6) {
            Text(scope.title)
                .font(.system(size: 12, weight: .medium))
            if !ScanScopes.defaults.contains(where: { $0.path == scope.path }) {
                Button {
                    ScanScopes.removeCustom(scope.path)
                    enabledPaths.remove(scope.path)
                    onChanged?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(isSelected ? .white : Theme.textSecondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(isSelected ? Color(hex: 0x3B82F6) : Theme.cardFill, in: Capsule())
        .onTapGesture {
            if isSelected {
                enabledPaths.remove(scope.path)
            } else {
                enabledPaths.insert(scope.path)
            }
        }
    }

    /// 添加自定义目录 chip
    private var addChip: some View {
        Button {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.message = "选择要加入扫描范围的目录"
            if panel.runModal() == .OK, let url = panel.url {
                ScanScopes.addCustom(url.path)
                enabledPaths.insert(url.path)
                onChanged?()
            }
        } label: {
            Label("目录", systemImage: "plus")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.cardFill, in: Capsule())
        }
        .buttonStyle(.plain)
        .help("添加自定义扫描目录")
    }
}
