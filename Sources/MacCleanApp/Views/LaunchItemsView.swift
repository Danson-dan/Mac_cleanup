/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 启动项管理页（参考设计稿表格版）——
 *               按应用聚合：应用程序（图标+名称）| 启用状态徽章（全部开启/部分开启/全部关闭）|
 *               设置启动项开关（写 plist Disabled）| 开机自启项 N 项 | 展开箭头；
 *               展开显示该应用各条目（域徽章/路径/Finder/单项移除）。顶部搜索框过滤。
 *               注意：开关在 launchd 重载（重启/重新登录）后生效。
 */

import SwiftUI
import AppKit
import MacCleanCore
import MacCleanServices
import RestoreKit

struct LaunchItemsView: View {

    @State private var viewModel = LaunchItemsViewModel()
    /// 展开的组
    @State private var expandedGroups: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().overlay(Theme.divider)
            content
        }
        .alert("操作完成", isPresented: $viewModel.showResultAlert) {
            Button("好的") { viewModel.reload() }
        } message: {
            Text(viewModel.resultSummary)
        }
        .task { viewModel.reload() }
    }

    /// 顶部：标题 + 搜索框
    private var headerBar: some View {
        HStack(spacing: 12) {
            Text("开机启动项管理")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
            Text("\(viewModel.groups.count) 个应用 · \(viewModel.totalCount) 项")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                TextField("搜索", text: $viewModel.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .frame(width: 180)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 9))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    /// 表格内容
    @ViewBuilder
    private var content: some View {
        if viewModel.groups.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "rocket")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.textTertiary)
                Text(viewModel.searchText.isEmpty ? "没有发现启动项" : "没有匹配的启动项")
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // 表头
            HStack {
                Text("应用程序").frame(maxWidth: .infinity, alignment: .leading)
                Text("启用状态").frame(width: 110, alignment: .center)
                Text("设置启动项").frame(width: 90, alignment: .center)
                Text("开机自启项").frame(width: 80, alignment: .center)
                Image(systemName: "chevron.down").frame(width: 24)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, 22)
            .padding(.vertical, 8)

            List {
                ForEach(viewModel.filteredGroups) { group in
                    VStack(spacing: 0) {
                        groupRow(group)
                        if expandedGroups.contains(group.id) {
                            detailRows(group)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)

            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 11))
                Text("开关在重启或重新登录后生效；展开可查看并移除单项（入恢复区 30 天可还原）")
                    .font(.system(size: 11))
            }
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, 22)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 组行（应用聚合）
    private func groupRow(_ group: LaunchAppGroup) -> some View {
        HStack(spacing: 14) {
            // 应用图标（模糊匹配 /Applications）
            if AppIconLookup.hasApp(group.appName) {
                Image(nsImage: AppIconLookup.icon(forAppName: group.appName))
                    .resizable()
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Theme.tint(for: .launchItems).opacity(0.14))
                    Image(systemName: "doc.badge.gearshape")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.tint(for: .launchItems))
                }
                .frame(width: 34, height: 34)
            }

            Text(group.appName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)
                .truncationMode(.middle)

            statusBadge(group.status)
                .frame(width: 110)

            Toggle("", isOn: Binding(
                get: { group.status != .allOff },
                set: { newValue in viewModel.setGroupEnabled(group, enabled: newValue) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .frame(width: 90)
            .disabled(viewModel.isBusy)

            Text("\(group.entries.count) 项")
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 80, alignment: .center)

            Button {
                if expandedGroups.contains(group.id) {
                    expandedGroups.remove(group.id)
                } else {
                    expandedGroups.insert(group.id)
                }
            } label: {
                Image(systemName: expandedGroups.contains(group.id) ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .buttonStyle(.plain)
            .frame(width: 24)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
    }

    /// 展开的条目行
    private func detailRows(_ group: LaunchAppGroup) -> some View {
        VStack(spacing: 0) {
            ForEach(group.entries) { entry in
                HStack(spacing: 12) {
                    Image(systemName: "doc.badge.gearshape")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.tint(for: .launchItems))
                    Text(entry.domain.rawValue)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.07), in: Capsule())
                        .frame(width: 90, alignment: .leading)
                    Text(entry.label)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(entry.isEnabled ? "已启用" : "已禁用")
                        .font(.caption2)
                        .foregroundStyle(entry.isEnabled ? .green : Theme.textTertiary)
                    Button {
                        FinderReveal.reveal(entry.path)
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.borderless)
                    .help("在 Finder 中显示")
                    Button("移除") {
                        viewModel.removeEntry(entry)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.isBusy)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.03))
            }
        }
        .transition(.opacity)
    }

    /// 状态徽章（全部开启=绿 / 部分开启=蓝 / 全部关闭=灰）
    private func statusBadge(_ status: LaunchGroupStatus) -> some View {
        let color: Color = {
            switch status {
            case .allOn: return .green
            case .partial: return Color(hex: 0x3B82F6)
            case .allOff: return .gray
            }
        }()
        return Text(status.rawValue)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
    }
}

/// 应用图标模糊查找（在常见应用目录按名称包含匹配）
enum AppIconLookup {
    static func hasApp(_ name: String) -> Bool {
        let fm = FileManager.default
        let key = name.lowercased()
        for dir in ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications"] {
            guard let children = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            if children.contains(where: { $0.hasSuffix(".app") && $0.lowercased().contains(key) }) { return true }
        }
        return false
    }

    static func icon(forAppName name: String) -> NSImage {
        let fm = FileManager.default
        let dirs = ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications"]
        let key = name.lowercased()
        for dir in dirs {
            guard let children = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            if let match = children.first(where: { $0.hasSuffix(".app") && $0.lowercased().contains(key) }) {
                return NSWorkspace.shared.icon(forFile: dir + "/" + match)
            }
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }
}

/// 启动项页视图模型
@Observable
@MainActor
final class LaunchItemsViewModel {

    var groups: [LaunchAppGroup] = []
    var searchText = ""
    var showResultAlert = false
    var resultSummary = ""
    var isBusy = false
    /// 移除确认弹窗（单项）
    var pendingRemove: LaunchItemEntry?

    var totalCount: Int { groups.reduce(0) { $0 + $1.entries.count } }

    /// 搜索过滤（应用名/Label）
    var filteredGroups: [LaunchAppGroup] {
        guard !searchText.isEmpty else { return groups }
        let query = searchText.lowercased()
        return groups.filter {
            $0.appName.lowercased().contains(query) ||
            $0.entries.contains { $0.label.lowercased().contains(query) }
        }
    }

    /// 刷新列表
    func reload() {
        let service = LaunchItemService()
        groups = service.scanGroups()
    }

    /// 组级开关（写全部条目的 Disabled）
    func setGroupEnabled(_ group: LaunchAppGroup, enabled: Bool) {
        guard !isBusy else { return }
        isBusy = true
        let service = LaunchItemService()
        Task {
            let failures = await service.setEnabled(enabled, for: group.entries)
            groups = service.scanGroups()
            isBusy = false
            if failures.isEmpty {
                resultSummary = enabled
                    ? "已启用 \(group.appName) 的 \(group.entries.count) 项启动项（重启/重新登录后生效）"
                    : "已禁用 \(group.appName) 的 \(group.entries.count) 项启动项（重启/重新登录后生效）"
            } else {
                resultSummary = "部分设置失败：\(failures.joined(separator: "；"))"
            }
            showResultAlert = true
            MacLog.app.infoPub("[启动项页] \(resultSummary)")
        }
    }

    /// 单项移除（入恢复区）
    func removeEntry(_ entry: LaunchItemEntry) {
        guard !isBusy else { return }
        isBusy = true
        let service = LaunchItemService()
        Task {
            let result = await service.remove(entries: [entry], restoreBin: RestoreBin())
            resultSummary = "已移入恢复区 \(result.movedCount)/\(result.attemptedCount) 项"
            if !result.skippedNotes.isEmpty { resultSummary += "；\(result.skippedNotes.joined(separator: "；"))" }
            groups = service.scanGroups()
            isBusy = false
            showResultAlert = true
        }
    }
}
