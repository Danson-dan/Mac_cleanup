/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 恢复站页面 —— 展示受管废纸篓全部条目，支持单条还原与过期清理。
 */

import SwiftUI
import MacCleanCore
import RestoreKit

struct RestoreBinView: View {

    @Environment(AppViewModel.self) private var appViewModel
    @State private var viewModel = RestoreBinViewModel()

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            if viewModel.entries.isEmpty {
                emptyState
            } else {
                entryList
            }
        }
        .navigationTitle("恢复站")
        .alert("还原失败", isPresented: $viewModel.showRestoreError) {
            Button("好的") {}
        } message: {
            Text(viewModel.restoreErrorMessage)
        }
        .task { await viewModel.reload(bin: appViewModel.restoreBin) }
    }

    /// 顶部信息栏
    private var headerBar: some View {
        HStack {
            Text("共 \(viewModel.entries.count) 条，占用 \(ByteSize.humanReadable(viewModel.totalBytes))，保留 \(viewModel.retentionDays) 天")
                .foregroundStyle(.secondary)
            Spacer()
            Button("刷新") { Task { await viewModel.reload(bin: appViewModel.restoreBin) } }
                .buttonStyle(.bordered)
            Button("清理过期") { Task { await viewModel.purgeExpired(bin: appViewModel.restoreBin) } }
                .buttonStyle(.bordered)
                .disabled(viewModel.entries.isEmpty)
        }
        .padding(16)
    }

    /// 条目列表
    private var entryList: some View {
        List {
            ForEach(viewModel.entries) { entry in
                HStack(spacing: 12) {
                    Image(systemName: entry.kind == .file ? "doc" : (entry.kind == .appBundle ? "app" : "folder"))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.displayName)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("原位置：\(entry.originalPath)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("\(entry.sourceNote) · \(entry.movedAt.formatted(date: .abbreviated, time: .shortened)) 移入")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Text(ByteSize.humanReadable(entry.sizeBytes))
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button {
                        FinderReveal.reveal(URL(fileURLWithPath: entry.trashPath))
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.borderless)
                    .help("在 Finder 中显示")
                    Button("还原") {
                        Task { await viewModel.restore(entryID: entry.id, bin: appViewModel.restoreBin) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.vertical, 2)
            }
        }
        .listStyle(.inset)
            .scrollContentBackground(.hidden)
    }

    /// 空状态
    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "trash.circle")
                .font(.system(size: 52))
                .foregroundStyle(.tertiary)
            Text("恢复区是空的")
                .foregroundStyle(.secondary)
            Text("所有清理项都会先进入这里，保留 30 天，随时可还原")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 恢复站视图模型
@Observable
@MainActor
final class RestoreBinViewModel {

    var entries: [RestoreEntry] = []
    var totalBytes: Int64 = 0
    var showRestoreError = false
    var restoreErrorMessage = ""

    var retentionDays: Int {
        UserDefaults.standard.integer(forKey: "macclean.restore.retentionDays").clamped(min: 1)
    }

    /// 重新加载清单
    func reload(bin: RestoreBin) async {
        await bin.loadManifest()
        entries = await bin.allEntries()
        totalBytes = await bin.totalSizeBytes()
        MacLog.app.debugPub("[恢复站] 刷新：\(entries.count) 条")
    }

    /// 还原单条
    func restore(entryID: String, bin: RestoreBin) async {
        do {
            try await bin.restore(entryID: entryID)
            await reload(bin: bin)
            MacLog.app.infoPub("[恢复站] 还原成功：\(entryID)")
        } catch {
            restoreErrorMessage = error.localizedDescription
            showRestoreError = true
            MacLog.app.errorPub("[恢复站] 还原失败：\(error.localizedDescription)")
        }
    }

    /// 清理过期条目
    func purgeExpired(bin: RestoreBin) async {
        do {
            _ = try await bin.purgeExpired()
            await reload(bin: bin)
        } catch {
            MacLog.app.errorPub("[恢复站] 过期清理失败：\(error.localizedDescription)")
        }
    }
}

extension Int {
    /// 防御性取值：UserDefaults 读到 0 时回落到默认 30 天
    func clamped(min lower: Int) -> Int {
        Swift.max(self, lower)
    }
}
