/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 启动项管理页 —— 列出用户域/系统域 LaunchAgents/LaunchDaemons，
 *               勾选移除（入恢复区 30 天可还原，系统域走管理员授权）。
 */

import SwiftUI
import AppKit
import MacCleanCore
import MacCleanServices
import RestoreKit

struct LaunchItemsView: View {

    @State private var viewModel = LaunchItemsViewModel()

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().overlay(Theme.divider)
            content
        }
        .safeAreaInset(edge: .bottom) {
            BottomActionBar(
                reScan: { viewModel.loadItems() },
                isEnabled: !viewModel.selectedItems.isEmpty,
                onClean: { viewModel.showConfirm = true },
                cleanTitle: "移除选中项"
            )
        }
        .confirmationDialog("确认移除启动项", isPresented: $viewModel.showConfirm, titleVisibility: .visible) {
            Button("移入恢复区（可还原）", role: .destructive) { viewModel.removeSelected() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("共 \(viewModel.selectedItems.count) 项。系统域启动项需要管理员授权；移除后相关服务下次登录不再自动运行")
        }
        .alert("移除完成", isPresented: $viewModel.showResultAlert) {
            Button("好的") { viewModel.loadItems() }
        } message: {
            Text(viewModel.resultSummary)
        }
        .task { viewModel.loadItems() }
    }

    /// 顶部说明
    private var headerBar: some View {
        HStack(spacing: 12) {
            ZStack {
                Image(systemName: "hexagon")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(Theme.tint(for: .launchItems))
                Image(systemName: "rocket.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 2) {
                Text("共 \(viewModel.items.count) 项启动项")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Text("移除后下次登录不再自动运行；移入恢复区可还原")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            if viewModel.isRemoving {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    /// 启动项列表
    @ViewBuilder
    private var content: some View {
        if viewModel.items.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "rocket")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.textTertiary)
                Text("没有发现启动项")
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(viewModel.items) { item in
                    HStack(spacing: 12) {
                        Toggle("", isOn: Binding(
                            get: { viewModel.isSelected(item) },
                            set: { _ in viewModel.toggle(item) }
                        ))
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.displayName)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(item.path.path)
                                .font(.caption2)
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Text(item.isSystemDomain ? "系统域" : "用户域")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                item.isSystemDomain ? Color(hex: 0xF472B6).opacity(0.8) : Color(hex: 0x3B82F6).opacity(0.8),
                                in: Capsule()
                            )
                        Button {
                            FinderReveal.reveal(item.path)
                        } label: {
                            Image(systemName: "folder")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .buttonStyle(.borderless)
                        .help("在 Finder 中显示")
                    }
                    .padding(.vertical, 3)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }
}

/// 启动项页视图模型
@Observable
@MainActor
final class LaunchItemsViewModel {

    var items: [LaunchItem] = []
    var selectedIDs: Set<String> = []
    var showConfirm = false
    var showResultAlert = false
    var resultSummary = ""
    var isRemoving = false

    var selectedItems: [LaunchItem] { items.filter { selectedIDs.contains($0.id) } }

    /// 加载启动项列表（轻量同步扫描）
    func loadItems() {
        let service = LaunchItemService()
        items = service.scan()
        selectedIDs = []
        MacLog.app.debugPub("[启动项页] 列表刷新：\(items.count) 项")
    }

    func toggle(_ item: LaunchItem) {
        if selectedIDs.contains(item.id) {
            selectedIDs.remove(item.id)
        } else {
            selectedIDs.insert(item.id)
        }
    }

    func isSelected(_ item: LaunchItem) -> Bool {
        selectedIDs.contains(item.id)
    }

    /// 移除选中项
    func removeSelected() {
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        isRemoving = true
        let service = LaunchItemService()
        Task {
            let result = await service.remove(items: targets, restoreBin: RestoreBin())
            resultSummary = "已移入恢复区 \(result.movedCount)/\(result.attemptedCount) 项"
            if !result.skippedNotes.isEmpty { resultSummary += "；\(result.skippedNotes.joined(separator: "；"))" }
            items.removeAll { selectedIDs.contains($0.id) }
            selectedIDs = []
            isRemoving = false
            showResultAlert = true
            MacLog.app.infoPub("[启动项页] 移除完成：\(resultSummary)")
        }
    }
}
