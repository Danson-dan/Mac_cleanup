/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 系统清理页 —— 扫描→勾选→清理主流程界面。
 *               safe 默认勾选、review 默认不勾、danger 不出现在本页（走设置解锁逻辑）。
 */

import SwiftUI
import QuickLook
import MacCleanCore
import MacCleanServices
import RestoreKit
import RuleKit

struct SystemCleanView: View {

    @State private var viewModel = SystemCleanViewModel()

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            content
        }
        .navigationTitle("系统清理")
        .safeAreaInset(edge: .bottom) {
            BottomActionBar(
                reScan: { Task { await viewModel.startScan() } },
                isScanning: viewModel.phase == .scanning,
                isIdle: viewModel.phase == .idle,
                isEnabled: !viewModel.selectedItems.isEmpty,
                onClean: { viewModel.showConfirm = true }
            )
        }
        .confirmationDialog(
            "确认清理",
            isPresented: $viewModel.showConfirm,
            titleVisibility: .visible
        ) {
            Button("移入恢复区（可还原）") { viewModel.startClean() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("共 \(viewModel.selectedItems.count) 项 / \(ByteSize.humanReadable(viewModel.selectedBytes))，全部先移入恢复区，保留 30 天可还原")
        }
        .alert("清理完成", isPresented: $viewModel.showResultAlert) {
            Button("好的") {}
        } message: {
            Text(viewModel.resultSummary)
        }
    }

    // MARK: - 顶部操作栏

    private var headerBar: some View {
        HStack(spacing: 12) {
            switch viewModel.phase {
            case .idle:
                Text("点击下方「开始扫描」查找可清理的垃圾")
                    .foregroundStyle(.secondary)
            case .scanning:
                ProgressView().controlSize(.small)
                Text("正在扫描…（实时进度见下方）")
                    .foregroundStyle(.secondary)
            case .ready:
                Text("可回收 \(ByteSize.humanReadable(viewModel.totalBytes)) / \(viewModel.items.count) 项")
                    .font(.headline)
                Button("全选安全项") { viewModel.selectAllSafe() }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.safeCount == viewModel.selectedItems.count)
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
            case .failed(let message):
                Label("扫描失败：\(message)", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Spacer()
                Button("重试") { Task { await viewModel.startScan() } }
                    .buttonStyle(.bordered)
            }
        }
        .padding(16)
    }

    // MARK: - 内容区

    @ViewBuilder
    private var content: some View {
        if viewModel.phase == .ready {
            // 按类别分组展示
            List {
                ForEach(viewModel.groupedSections, id: \.key) { section in
                    Section {
                        ForEach(section.value) { item in
                            CleanItemRow(
                                item: item,
                                isSelected: viewModel.isSelected(item),
                                onToggle: { viewModel.toggle(item) }
                            )
                        }
                    } header: {
                        HStack {
                            Text(section.key)
                            Spacer()
                            Text(ByteSize.humanReadable(section.value.reduce(0) { $0 + $1.sizeBytes }))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        } else if viewModel.phase == .scanning {
            ScanningView(statusLines: viewModel.progressLines, caption: "safe 级默认勾选，review 级需要你确认，全部进入恢复区可还原")
        } else {
            VStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 48))
                    .foregroundStyle(.tertiary)
                Text("点击\"开始扫描\"查找可清理的垃圾")
                    .foregroundStyle(.secondary)
                Text("safe 级默认勾选，review 级需要你确认，全部进入恢复区可还原")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// 单个清理项行
struct CleanItemRow: View {
    let item: CleanItem
    let isSelected: Bool
    let onToggle: () -> Void
    @State private var showDetail = false
    @State private var previewURL: URL?

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(get: { isSelected }, set: { _ in onToggle() }))
                .toggleStyle(.checkbox)
                .labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                Text(item.path.lastPathComponent)
                    .font(.body)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.path.deletingLastPathComponent().path)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let note = item.note, !note.isEmpty {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer()
            SafetyBadge(safety: item.safety)
            Text(ByteSize.humanReadable(item.sizeBytes))
                .font(.body.monospacedDigit())
                .frame(minWidth: 80, alignment: .trailing)
            // 行内操作：在 Finder 中显示 / 查看详情
            HStack(spacing: 6) {
                RowActionButton(systemName: "folder", helpText: "在 Finder 中显示") {
                    FinderReveal.reveal(item.path)
                }
                RowActionButton(systemName: "info.circle", helpText: "查看详情") {
                    showDetail = true
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            // 点击行 → 弹出文件预览（Quick Look）；目录则弹详情面板
            if item.isDirectory {
                showDetail = true
            } else {
                previewURL = item.path
            }
        }
        .quickLookPreview($previewURL)
        .sheet(isPresented: $showDetail) { CleanItemDetailSheet(item: item) }
        .padding(.vertical, 2)
    }
}

/// 系统清理页视图模型
@Observable
@MainActor
final class SystemCleanViewModel {

    /// 页面流程状态
    enum Phase: Equatable {
        case idle, scanning, ready, cleaning, done, failed(String)
    }

    var phase: Phase = .idle
    var items: [CleanItem] = []
    var selectedIDs: Set<String> = []
    var showConfirm = false
    var showResultAlert = false
    var resultSummary = ""
    var lastFreedBytes: Int64 = 0
    /// 扫描进度行（最新在最后，滚动显示）
    var progressLines: [String] = []

    /// 可回收总字节
    var totalBytes: Int64 { items.reduce(0) { $0 + $1.sizeBytes } }
    /// safe 级数量
    var safeCount: Int { items.filter { $0.safety == .safe }.count }
    /// 选中项
    var selectedItems: [CleanItem] { items.filter { selectedIDs.contains($0.id) } }
    /// 选中项总字节
    var selectedBytes: Int64 { selectedItems.reduce(0) { $0 + $1.sizeBytes } }

    /// 按规则类别分组（key=类别中文名，value=该项组按大小降序；组间按小计大小降序）
    var groupedSections: [(key: String, value: [CleanItem])] {
        // 分步构建，避免复杂表达式让类型检查超时
        var grouped: [String: [CleanItem]] = [:]
        for item in items {
            let title = categoryTitle(for: item)
            grouped[title, default: []].append(item)
        }
        var sections: [(key: String, value: [CleanItem])] = []
        for (key, value) in grouped {
            let sorted = value.sorted { $0.sizeBytes > $1.sizeBytes }
            sections.append((key: key, value: sorted))
        }
        sections.sort { subtotal($0.value) > subtotal($1.value) }
        return sections
    }

    /// 清理项的类别中文标题
    private func categoryTitle(for item: CleanItem) -> String {
        guard let raw = item.groupID, let category = CleanCategory(rawValue: raw) else {
            return "其他"
        }
        return category.title
    }

    /// 计算一组清理项的总字节
    private func subtotal(_ items: [CleanItem]) -> Int64 {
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
        let service = SystemCleanService(restoreBin: RestoreBin())
        let result = await service.scan(onProgress: makeProgressCallback())
        items = result.items
        // 默认勾选：safe 级（review 需用户手动确认）
        selectedIDs = Set(items.filter { $0.safety.isDefaultSelected }.map { $0.id })
        phase = .ready
        MacLog.app.infoPub("[系统清理页] 扫描完成：\(items.count) 项，默认勾选 \(selectedIDs.count) 项")
    }

    /// 勾选切换（danger 锁定兜底：正常不会出现 danger 项）
    func toggle(_ item: CleanItem) {
        if item.safety.requiresUnlock && !WhitelistManager.isDangerUnlocked {
            MacLog.app.infoPub("[系统清理页] danger 项被锁定，禁止勾选：\(item.path.path)")
            return
        }
        if selectedIDs.contains(item.id) {
            selectedIDs.remove(item.id)
        } else {
            selectedIDs.insert(item.id)
        }
    }

    /// 是否选中
    func isSelected(_ item: CleanItem) -> Bool {
        selectedIDs.contains(item.id)
    }

    /// 全选 safe 级
    func selectAllSafe() {
        selectedIDs = Set(items.filter { $0.safety == .safe }.map { $0.id })
    }

    /// 执行清理
    func startClean() {
        guard !selectedItems.isEmpty else { return }
        phase = .cleaning
        let toClean = selectedItems
        let service = SystemCleanService(restoreBin: RestoreBin())
        Task {
            let result = await service.clean(items: toClean)
            lastFreedBytes = result.freedBytes
            resultSummary = "成功移入恢复区 \(result.movedCount)/\(result.attemptedCount) 项，释放 \(ByteSize.humanReadable(result.freedBytes))"
            if !result.skippedNotes.isEmpty {
                resultSummary += "；跳过 \(result.skippedNotes.count) 项"
            }
            items = [] // 清完刷新列表
            phase = .done
            showResultAlert = true
            MacLog.app.infoPub("[系统清理页] 清理完成：\(resultSummary)")
        }
    }
}
