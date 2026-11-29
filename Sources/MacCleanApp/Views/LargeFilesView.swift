/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 大文件扫描页 —— 阈值可选，结果列表带分类标注与 QuickLook 预览，勾选移入恢复区。
 */

import SwiftUI
import QuickLook
import MacCleanCore
import MacCleanServices
import RestoreKit

struct LargeFilesView: View {

    @State private var viewModel = LargeFilesViewModel()

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            content
        }
        .navigationTitle("大文件")
        .confirmationDialog("确认清理大文件", isPresented: $viewModel.showConfirm, titleVisibility: .visible) {
            Button("移入恢复区（可还原）") { viewModel.startClean() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("共 \(viewModel.selectedItems.count) 个文件 / \(ByteSize.humanReadable(viewModel.selectedBytes))")
        }
        .alert("清理完成", isPresented: $viewModel.showResultAlert) {
            Button("好的") {}
        } message: {
            Text(viewModel.resultSummary)
        }
    }

    /// 顶部操作栏
    private var headerBar: some View {
        HStack(spacing: 12) {
            Picker("阈值", selection: $viewModel.threshold) {
                Text("≥ 50 MB").tag(Int64(50 * 1024 * 1024))
                Text("≥ 100 MB").tag(Int64(100 * 1024 * 1024))
                Text("≥ 500 MB").tag(Int64(500 * 1024 * 1024))
                Text("≥ 1 GB").tag(Int64(1024 * 1024 * 1024))
            }
            .frame(width: 130)
            .onChange(of: viewModel.threshold) { _, _ in
                Task { await viewModel.startScan() }
            }

            switch viewModel.phase {
            case .idle:
                Button("开始扫描") { Task { await viewModel.startScan() } }
                    .buttonStyle(.borderedProminent)
            case .scanning:
                ProgressView().controlSize(.small)
                Text("正在扫描主目录…（全盘遍历需要一点时间）")
                    .foregroundStyle(.secondary)
            case .ready:
                Text("发现 \(ByteSize.humanReadable(viewModel.totalBytes)) / \(viewModel.items.count) 个文件")
                    .font(.headline)
                Spacer()
                Button("清理选中项") { viewModel.showConfirm = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.selectedItems.isEmpty)
            case .done:
                Label("已释放 \(ByteSize.humanReadable(viewModel.lastFreedBytes))", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Spacer()
                Button("重新扫描") { Task { await viewModel.startScan() } }
                    .buttonStyle(.bordered)
            }
        }
        .padding(16)
    }

    /// 结果列表
    @ViewBuilder
    private var content: some View {
        if viewModel.phase == .ready {
            List {
                ForEach(viewModel.items) { item in
                    LargeFileRow(
                        item: item,
                        isSelected: viewModel.isSelected(item),
                        onToggle: { viewModel.toggle(item) },
                        onPreview: { viewModel.previewURL = item.path }
                    )
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .quickLookPreview($viewModel.previewURL)
        } else {
            VStack(spacing: 12) {
                Image(systemName: "doc.badge.magnifyingglass")
                    .font(.system(size: 48))
                    .foregroundStyle(.tertiary)
                Text("按阈值扫描主目录中的大文件")
                    .foregroundStyle(.secondary)
                Text("空格键预览 · iCloud 占位文件自动标记且不可清理")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// 大文件行
struct LargeFileRow: View {
    let item: CleanItem
    let isSelected: Bool
    let onToggle: () -> Void
    let onPreview: () -> Void
    @State private var showDetail = false

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(get: { isSelected }, set: { _ in onToggle() }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(item.isICloudPlaceholder)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.path.deletingLastPathComponent().path)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if item.isICloudPlaceholder {
                Label("iCloud", systemImage: "icloud")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text(item.groupID ?? "其他")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
            }
            if let modified = item.modifiedAt {
                Text(modified.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Button {
                onPreview()
            } label: {
                Image(systemName: "eye")
            }
            .buttonStyle(.borderless)
            Text(ByteSize.humanReadable(item.sizeBytes))
                .font(.body.monospacedDigit())
                .frame(minWidth: 85, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .onTapGesture { showDetail = true }
        .sheet(isPresented: $showDetail) { CleanItemDetailSheet(item: item) }
        .padding(.vertical, 2)
    }
}

    // 点击行查看详情
    var detailTap: some View { EmptyView() }

/// 大文件页视图模型
@Observable
@MainActor
final class LargeFilesViewModel {

    enum Phase: Equatable {
        case idle, scanning, ready, done
    }

    var phase: Phase = .idle
    var threshold: Int64 = 100 * 1024 * 1024
    var items: [CleanItem] = []
    var selectedIDs: Set<String> = []
    var showConfirm = false
    var showResultAlert = false
    var resultSummary = ""
    var lastFreedBytes: Int64 = 0
    var previewURL: URL?

    var totalBytes: Int64 {
        var total: Int64 = 0
        for item in items { total += item.sizeBytes }
        return total
    }
    var selectedItems: [CleanItem] { items.filter { selectedIDs.contains($0.id) } }
    var selectedBytes: Int64 {
        var total: Int64 = 0
        for item in selectedItems { total += item.sizeBytes }
        return total
    }

    /// 开始扫描
    func startScan() async {
        phase = .scanning
        selectedIDs = []
        let result = await LargeFileService.scan(minFileSize: threshold)
        items = result.items
        phase = .ready
    }

    func toggle(_ item: CleanItem) {
        // iCloud 占位文件不可清理
        guard !item.isICloudPlaceholder else { return }
        if selectedIDs.contains(item.id) {
            selectedIDs.remove(item.id)
        } else {
            selectedIDs.insert(item.id)
        }
    }

    func isSelected(_ item: CleanItem) -> Bool {
        selectedIDs.contains(item.id)
    }

    /// 执行清理（走系统清理服务，复用恢复区与白名单逻辑）
    func startClean() {
        guard !selectedItems.isEmpty else { return }
        phase = .scanning
        let targets = selectedItems
        let service = SystemCleanService(restoreBin: RestoreBin())
        Task {
            let result = await service.clean(items: targets)
            lastFreedBytes = result.freedBytes
            resultSummary = "已移入恢复区 \(result.movedCount)/\(result.attemptedCount) 项，释放 \(ByteSize.humanReadable(result.freedBytes))"
            items.removeAll { selectedIDs.contains($0.id) }
            selectedIDs = []
            phase = .done
            showResultAlert = true
        }
    }
}
