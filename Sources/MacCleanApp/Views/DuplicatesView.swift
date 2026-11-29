/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 重复文件页 —— 三阶段哈希检测结果分组展示，每组建议保留一个，勾选其余清理。
 */

import SwiftUI
import MacCleanCore
import MacCleanServices
import RestoreKit

struct DuplicatesView: View {

    @State private var viewModel = DuplicatesViewModel()

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            content
        }
        .navigationTitle("重复文件")
        .safeAreaInset(edge: .bottom) {
            BottomActionBar(
                reScan: { Task { await viewModel.startScan() } },
                isScanning: viewModel.phase == .scanning,
                isIdle: viewModel.phase == .idle,
                isEnabled: !viewModel.selectedFiles.isEmpty,
                onClean: { viewModel.showConfirm = true }
            )
        }
        .confirmationDialog("确认清理重复文件", isPresented: $viewModel.showConfirm, titleVisibility: .visible) {
            Button("移入恢复区（可还原）") { viewModel.startClean() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("共 \(viewModel.selectedFiles.count) 个文件 / \(ByteSize.humanReadable(viewModel.selectedBytes))。每组至少保留一个文件")
        }
        .alert("清理完成", isPresented: $viewModel.showResultAlert) {
            Button("好的") {}
        } message: {
            Text(viewModel.resultSummary)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            switch viewModel.phase {
            case .idle:
                Text("三阶段哈希（尺寸→部分指纹→全量）精确检测内容相同的文件")
                    .foregroundStyle(.secondary)
                Button("开始扫描") { Task { await viewModel.startScan() } }
                    .buttonStyle(.borderedProminent)
            case .scanning:
                ProgressView().controlSize(.small)
                Text("正在扫描与哈希…（阶段 2/3 是 IO 密集操作）")
                    .foregroundStyle(.secondary)
            case .ready:
                Text("\(viewModel.groups.count) 组重复，可释放 \(ByteSize.humanReadable(viewModel.reclaimableBytes))")
                    .font(.headline)
                Spacer()
                Button("重新扫描") { Task { await viewModel.startScan() } }
                    .buttonStyle(.bordered)
            case .done:
                Label("已释放 \(ByteSize.humanReadable(viewModel.lastFreedBytes))", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Spacer()
                Button("重新扫描") { Task { await viewModel.startScan() } }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.phase == .ready {
            List {
                ForEach(viewModel.groups) { group in
                    Section {
                        ForEach(Array(group.files.enumerated()), id: \.element.id) { index, file in
                            DuplicateFileRow(
                                file: file,
                                isKeepCandidate: index == 0,
                                isSelected: viewModel.isSelected(file),
                                onToggle: { viewModel.toggle(file) }
                            )
                        }
                    } header: {
                        HStack {
                            Text("组 \(group.id.prefix(8)) · \(group.files.count) 个副本 · 单文件 \(ByteSize.humanReadable(group.fileSizeBytes))")
                            Spacer()
                            Text("可释放 \(ByteSize.humanReadable(group.reclaimableBytes))").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        } else if viewModel.phase == .scanning {
            ScanningView(statusLines: viewModel.progressLines, caption: "范围：桌面 / 文档 / 下载 / 图片 / 影片 / 音乐 · 阈值 1MB")
        } else {
            VStack(spacing: 12) {
                Image(systemName: "square.on.square")
                    .font(.system(size: 48))
                    .foregroundStyle(.tertiary)
                Text("检测常用目录中内容完全相同的文件")
                    .foregroundStyle(.secondary)
                Text("范围：桌面 / 文档 / 下载 / 图片 / 影片 / 音乐 · 阈值 1MB")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// 重复文件行（组内首个是保留建议）
struct DuplicateFileRow: View {
    let file: CleanItem
    let isKeepCandidate: Bool
    let isSelected: Bool
    let onToggle: () -> Void
    @State private var showDetail = false

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(get: { isSelected }, set: { _ in onToggle() }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(isKeepCandidate)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(file.path.lastPathComponent).lineLimit(1)
                    if isKeepCandidate {
                        Text("建议保留")
                            .font(.caption2)
                            .foregroundStyle(.green)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.green.opacity(0.12), in: Capsule())
                    }
                }
                Text(file.path.deletingLastPathComponent().path)
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let modified = file.modifiedAt {
                Text(modified.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            Text(ByteSize.humanReadable(file.sizeBytes))
                .font(.body.monospacedDigit())
                .frame(minWidth: 80, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .onTapGesture { showDetail = true }
        .sheet(isPresented: $showDetail) { CleanItemDetailSheet(item: file) }
        .padding(.vertical, 2)
    }
}

/// 重复文件页视图模型
@Observable
@MainActor
final class DuplicatesViewModel {

    enum Phase: Equatable {
        case idle, scanning, ready, done
    }

    var phase: Phase = .idle
    /// 已启用的扫描范围（默认全部）
    var enabledScopePaths: Set<String> = Set(ScanScopes.all().map { $0.path })
    var groups: [DuplicateGroup] = []
    var selectedIDs: Set<String> = []
    var showConfirm = false
    var showResultAlert = false
    var resultSummary = ""
    var lastFreedBytes: Int64 = 0
    /// 扫描进度行（最新在最后，滚动显示）
    var progressLines: [String] = []

    var reclaimableBytes: Int64 {
        var total: Int64 = 0
        for group in groups { total += group.reclaimableBytes }
        return total
    }
    /// 选中文件（每组的非保留项）
    var selectedFiles: [CleanItem] {
        var result: [CleanItem] = []
        for group in groups {
            for (index, file) in group.files.enumerated() where index > 0 && selectedIDs.contains(file.id) {
                result.append(file)
            }
        }
        return result
    }
    var selectedBytes: Int64 {
        var total: Int64 = 0
        for file in selectedFiles { total += file.sizeBytes }
        return total
    }

    /// 追加进度行（保留最近 8 条）
    func appendProgress(_ line: String) {
        progressLines.append(line)
        if progressLines.count > 8 {
            progressLines.removeFirst(progressLines.count - 8)
        }
    }

    /// 生成线程安全的进度回调（切回主线程更新 UI）
    func makeProgressCallback() -> @Sendable (String) -> Void {
        { [weak self] line in
            Task { @MainActor [weak self] in
                self?.appendProgress(line)
            }
        }
    }

    func startScan() async {
        phase = .scanning
        progressLines = []
        let service = DuplicateService()
        let roots = enabledScopePaths.isEmpty ? nil : enabledScopePaths.map { URL(fileURLWithPath: $0) }
        groups = await service.scan(roots: roots, minFileSize: 1024 * 1024, onProgress: makeProgressCallback())
        // 默认勾选：每组除保留项外的所有副本
        selectedIDs = []
        for group in groups {
            for (index, file) in group.files.enumerated() where index > 0 {
                selectedIDs.insert(file.id)
            }
        }
        phase = .ready
    }

    func toggle(_ file: CleanItem) {
        if selectedIDs.contains(file.id) {
            selectedIDs.remove(file.id)
        } else {
            selectedIDs.insert(file.id)
        }
    }

    func isSelected(_ file: CleanItem) -> Bool {
        selectedIDs.contains(file.id)
    }

    func startClean() {
        let targets = selectedFiles
        guard !targets.isEmpty else { return }
        phase = .scanning
        let service = SystemCleanService(restoreBin: RestoreBin())
        Task {
            let result = await service.clean(items: targets)
            lastFreedBytes = result.freedBytes
            resultSummary = "已移入恢复区 \(result.movedCount)/\(result.attemptedCount) 个文件，释放 \(ByteSize.humanReadable(result.freedBytes))"
            // 从组中移除已删文件
            let deleted = Set(targets.map { $0.id })
            groups = groups.compactMap { group in
                let remaining = group.files.filter { !deleted.contains($0.id) }
                return remaining.count >= 2 ? DuplicateGroup(id: group.id, files: remaining) : nil
            }
            selectedIDs = []
            phase = .done
            showResultAlert = true
        }
    }
}
