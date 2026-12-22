/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: AI 缓存清理页 —— 按工具分组展示扫描结果，勾选清理。
 *               review 级默认不勾；被应用占用的规则整条禁用。
 */

import SwiftUI
import QuickLook
import MacCleanCore
import MacCleanServices
import AgentRegistryKit
import RestoreKit

struct AICacheView: View {

    @State private var viewModel = AICacheViewModel()

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            content
        }
        .navigationTitle("AI 缓存清理")
        .safeAreaInset(edge: .bottom) {
            BottomActionBar(
                reScan: { Task { await viewModel.startScan() } },
                isScanning: viewModel.phase == .scanning,
                isIdle: viewModel.phase == .idle,
                isEnabled: !viewModel.selectedResults.isEmpty,
                onClean: { viewModel.showConfirm = true }
            )
        }
        .confirmationDialog("确认清理 AI 缓存", isPresented: $viewModel.showConfirm, titleVisibility: .visible) {
            Button("移入恢复区（可还原）") { viewModel.startClean() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("共 \(viewModel.selectedResults.count) 条规则 / \(ByteSize.humanReadable(viewModel.selectedBytes))。会话记录与模型权重删除后不可自动重建，请逐项确认")
        }
        .alert("清理完成", isPresented: $viewModel.showResultAlert) {
            Button("好的") { Task { await viewModel.startScan() } }
        } message: {
            Text(viewModel.resultSummary)
        }
    }

    /// 顶部操作栏
    private var headerBar: some View {
        HStack(spacing: 12) {
            switch viewModel.phase {
            case .idle:
                Text("点击下方「开始扫描」查找 AI 工具的会话记录、缓存与模型文件")
                    .foregroundStyle(.secondary)
            case .scanning:
                ProgressView().controlSize(.small)
                Text("正在扫描 \(AgentRegistry.tools.count) 个工具…")
                    .foregroundStyle(.secondary)
            case .ready:
                Text("发现 \(ByteSize.humanReadable(viewModel.totalBytes)) / \(viewModel.results.count) 条")
                    .font(.headline)
                Spacer()
                Button("重新扫描") { Task { await viewModel.startScan() } }
                    .buttonStyle(.bordered)
            case .cleaning:
                ProgressView().controlSize(.small)
                Text("正在移入恢复区…")
                    .foregroundStyle(.secondary)
            case .done:
                Label("已释放 \(ByteSize.humanReadable(viewModel.lastFreedBytes))", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Spacer()
                Button("再次扫描") { Task { await viewModel.startScan() } }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
    }

    /// 内容区：按工具分组
    @ViewBuilder
    private var content: some View {
        if viewModel.phase == .ready {
            List {
                ForEach(viewModel.groupedByTool, id: \.key) { group in
                    Section {
                        ForEach(group.value) { result in
                            AgentResultRow(
                                result: result,
                                isSelected: viewModel.isSelected(result),
                                onToggle: { viewModel.toggle(result) }
                            )
                        }
                    } header: {
                        Label(group.key, systemImage: group.value.first?.toolSymbol ?? "cpu")
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        } else if viewModel.phase == .scanning || viewModel.phase == .cleaning {
            ScanningView(statusLines: viewModel.progressLines)
        } else {
            VStack(spacing: 12) {
                Image(systemName: "cpu")
                    .font(.system(size: 48))
                    .foregroundStyle(.tertiary)
                Text("扫描 Claude Code / Codex / Cursor / Ollama / HuggingFace 等工具的目录")
                    .foregroundStyle(.secondary)
                Text("会话/记忆/配置类为危险项默认锁定；模型权重会明示重下成本")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// 单条 AI 规则行
struct AgentResultRow: View {
    let result: AgentScanResult
    let isSelected: Bool
    let onToggle: () -> Void
    @State private var previewURL: URL?

    /// 展示路径对应的 URL（~ 展开）
    private var targetURL: URL {
        URL(fileURLWithPath: (result.displayPath as NSString).expandingTildeInPath)
    }

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(get: { isSelected }, set: { _ in onToggle() }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(!result.blockedByRunning.isEmpty)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.displayPath)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(result.note)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
            Spacer()
            if !result.blockedByRunning.isEmpty {
                Label("\(result.blockedByRunning.joined(separator: ", ")) 运行中", systemImage: "pause.circle")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            Button {
                let expanded = (result.displayPath as NSString).expandingTildeInPath
                FinderReveal.reveal(URL(fileURLWithPath: expanded))
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.borderless)
            .help("在 Finder 中显示")
            Text("\(result.fileCount) 项")
                .font(.caption2)
                .foregroundStyle(.secondary)
            SafetyBadge(safety: result.safety)
            Text(ByteSize.humanReadable(result.sizeBytes))
                .font(.body.monospacedDigit())
                .frame(minWidth: 80, alignment: .trailing)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { previewURL = targetURL }
        .quickLookPreview($previewURL)
    }
}

/// AI 缓存页视图模型
@Observable
@MainActor
final class AICacheViewModel {

    enum Phase: Equatable {
        case idle, scanning, ready, cleaning, done
    }

    var phase: Phase = .idle
    var results: [AgentScanResult] = []
    var selectedIDs: Set<String> = []
    var showConfirm = false
    var showResultAlert = false
    var resultSummary = ""
    var lastFreedBytes: Int64 = 0
    /// 扫描进度行（最新在最后，滚动显示）
    var progressLines: [String] = []

    var totalBytes: Int64 { results.reduce(0) { $0 + $1.sizeBytes } }
    var selectedResults: [AgentScanResult] { results.filter { selectedIDs.contains($0.id) } }
    var selectedBytes: Int64 { selectedResults.reduce(0) { $0 + $1.sizeBytes } }

    /// 按工具名分组（组内按大小降序）
    var groupedByTool: [(key: String, value: [AgentScanResult])] {
        var grouped: [String: [AgentScanResult]] = [:]
        for result in results {
            grouped[result.toolName, default: []].append(result)
        }
        var sections: [(key: String, value: [AgentScanResult])] = []
        for (key, value) in grouped {
            sections.append((key: key, value: value.sorted { $0.sizeBytes > $1.sizeBytes }))
        }
        sections.sort { subtotal($0.value) > subtotal($1.value) }
        return sections
    }

    private func subtotal(_ items: [AgentScanResult]) -> Int64 {
        var total: Int64 = 0
        for item in items { total += item.sizeBytes }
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

    /// 开始扫描
    func startScan() async {
        phase = .scanning
        progressLines = []
        let service = AICacheService(restoreBin: RestoreBin())
        results = await service.scan(onProgress: makeProgressCallback())
        // 默认勾选：safe 级且未被占用
        selectedIDs = Set(results.filter { $0.safety.isDefaultSelected && $0.blockedByRunning.isEmpty }.map { $0.id })
        phase = .ready
    }

    /// 勾选切换（占用中的规则禁选）
    func toggle(_ result: AgentScanResult) {
        guard result.blockedByRunning.isEmpty else { return }
        if selectedIDs.contains(result.id) {
            selectedIDs.remove(result.id)
        } else {
            selectedIDs.insert(result.id)
        }
    }

    func isSelected(_ result: AgentScanResult) -> Bool {
        selectedIDs.contains(result.id)
    }

    /// 执行清理
    func startClean() {
        guard !selectedResults.isEmpty else { return }
        phase = .cleaning
        let targets = selectedResults
        let service = AICacheService(restoreBin: RestoreBin())
        Task {
            let result = await service.clean(results: targets)
            lastFreedBytes = result.freedBytes
            resultSummary = "成功移入恢复区 \(result.movedCount) 项，释放 \(ByteSize.humanReadable(result.freedBytes))"
            if !result.skippedNotes.isEmpty { resultSummary += "；\(result.skippedNotes.joined(separator: "；"))" }
            phase = .done
            showResultAlert = true
        }
    }
}
