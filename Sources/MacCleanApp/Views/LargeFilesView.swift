/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 大文件页 —— 参照设计稿表格化布局：
 *               顶部统计头（六边形徽标 + 发现数量/可释放空间 + 分类筛选 chips），
 *               中部文件表格（复选/图标/文件名/大小/分类/修改时间/操作建议），
 *               底部重新扫描 + 渐变「清理选中项」CTA。行点击弹出详情，预览按钮快速查看。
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
            ScopePicker(enabledPaths: $viewModel.enabledScopePaths)
            Divider().overlay(Theme.divider)
            content
        }
        .safeAreaInset(edge: .bottom) {
            bottomBar
        }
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

    // MARK: - 顶部统计头

    private var headerBar: some View {
        HStack(spacing: 14) {
            // 六边形徽标
            ZStack {
                Image(systemName: "hexagon")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(Theme.accentGradient)
                Image(systemName: "hexagon.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 48, height: 48)

            // 统计数字
            HStack(spacing: 22) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("发现大文件 \(viewModel.items.count) 个")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                    Text("阈值 \(ByteSize.humanReadable(viewModel.threshold))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("可释放空间")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                    Text(ByteSize.humanReadable(viewModel.totalBytes))
                        .font(.system(size: 16, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color(hex: 0x67E8F9))
                }
            }

            Spacer()

            // 分类筛选 chips + 阈值菜单
            HStack(spacing: 8) {
                ForEach(viewModel.availableCategories, id: \.self) { category in
                    chip(category)
                }
                Menu {
                    Picker("阈值", selection: $viewModel.threshold) {
                        Text("≥ 50 MB").tag(Int64(50 * 1024 * 1024))
                        Text("≥ 100 MB").tag(Int64(100 * 1024 * 1024))
                        Text("≥ 500 MB").tag(Int64(500 * 1024 * 1024))
                        Text("≥ 1 GB").tag(Int64(1024 * 1024 * 1024))
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("阈值", systemImage: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    /// 分类筛选 chip（选中高亮）
    private func chip(_ category: String) -> some View {
        let isSelected = viewModel.selectedCategory == category
        return Button {
            viewModel.selectedCategory = category
        } label: {
            Text(category)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isSelected ? .white : Theme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? Color(hex: 0x3B82F6) : Theme.cardFill, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 表格内容

    @ViewBuilder
    private var content: some View {
        switch viewModel.phase {
        case .scanning:
            ScanningView(statusLines: viewModel.progressLines, caption: "全盘元数据遍历，iCloud 占位文件自动标记")
        case .ready:
            List {
                ForEach(viewModel.filteredItems) { item in
                    LargeFileRow(
                        item: item,
                        isSelected: viewModel.isSelected(item),
                        onToggle: { viewModel.toggle(item) },
                        onPreview: { viewModel.previewURL = item.path }
                    )
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .quickLookPreview($viewModel.previewURL)
        default:
            VStack(spacing: 12) {
                Image(systemName: "doc.badge.magnifyingglass")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.textTertiary)
                Text("扫描主目录查找大文件")
                    .foregroundStyle(Theme.textSecondary)
                Button {
                    Task { await viewModel.startScan() }
                } label: {
                    Text("开始扫描")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 30)
                        .padding(.vertical, 11)
                        .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                Text("预览按钮快速查看 · 点击行查看详情 · iCloud 占位文件自动标记")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - 底部操作栏

    private var bottomBar: some View {
        BottomActionBar(
            reScan: { Task { await viewModel.startScan() } },
            isScanning: viewModel.phase == .scanning,
            isIdle: viewModel.phase == .idle,
            isEnabled: !viewModel.selectedItems.isEmpty,
            onClean: { viewModel.showConfirm = true }
        )
    }
}

/// 大文件表格行
struct LargeFileRow: View {
    let item: CleanItem
    let isSelected: Bool
    let onToggle: () -> Void
    let onPreview: () -> Void
    @State private var showDetail = false
    @State private var previewURL: URL?

    /// 是否"建议清理"（≥ 1GB）
    private var isRecommended: Bool {
        item.sizeBytes >= 1024 * 1024 * 1024
    }

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(get: { isSelected }, set: { _ in onToggle() }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(item.isICloudPlaceholder)
            Image(systemName: iconForType)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.white)
                Text(item.path.deletingLastPathComponent().path)
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if item.isICloudPlaceholder {
                Label("iCloud", systemImage: "icloud")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Text(item.groupID ?? "其他")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.07), in: Capsule())
            }
            if let modified = item.modifiedAt {
                Text(modified.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .frame(minWidth: 62, alignment: .trailing)
            }
            // 操作列：建议清理徽章 / 预览
            if isRecommended {
                Text("建议清理")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(hex: 0x3B82F6), in: Capsule())
            } else {
                Button {
                    onPreview()
                } label: {
                    Image(systemName: "eye")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.borderless)
                .help("预览")
            }
            Text(ByteSize.humanReadable(item.sizeBytes))
                .font(.body.monospacedDigit())
                .foregroundStyle(.white)
                .frame(minWidth: 85, alignment: .trailing)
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
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            if item.isDirectory { showDetail = true } else { previewURL = item.path }
        }
        .quickLookPreview($previewURL)
        .sheet(isPresented: $showDetail) { CleanItemDetailSheet(item: item) }
    }

    private var iconForType: String {
        switch item.groupID {
        case "视频": return "film"
        case "镜像/安装包": return "shippingbox"
        case "归档": return "doc.zipper"
        case "模型权重": return "cpu"
        default: return "doc"
        }
    }
}

/// 大文件页视图模型
@Observable
@MainActor
final class LargeFilesViewModel {

    enum Phase: Equatable {
        case idle, scanning, ready, done
    }

    var phase: Phase = .idle
    var threshold: Int64 = 100 * 1024 * 1024
    /// 已启用的扫描范围（默认全部常用目录，避免全盘扫描过慢）
    var enabledScopePaths: Set<String> = Set(ScanScopes.all().map { $0.path })
    var items: [CleanItem] = []
    var selectedIDs: Set<String> = []
    var selectedCategory = "全部"
    var showConfirm = false
    var showResultAlert = false
    var resultSummary = ""
    var lastFreedBytes: Int64 = 0
    var previewURL: URL?
    /// 扫描进度行（最新在最后，滚动显示）
    var progressLines: [String] = []

    /// 可用分类（从扫描结果动态生成，全部在最前）
    var availableCategories: [String] {
        var categories: Set<String> = []
        for item in items {
            if let group = item.groupID { categories.insert(group) }
        }
        return ["全部"] + categories.sorted()
    }

    /// 按分类过滤
    var filteredItems: [CleanItem] {
        guard selectedCategory != "全部" else { return items }
        return items.filter { $0.groupID == selectedCategory }
    }

    var totalBytes: Int64 {
        var total: Int64 = 0
        for item in filteredItems { total += item.sizeBytes }
        return total
    }
    var selectedItems: [CleanItem] { items.filter { selectedIDs.contains($0.id) } }
    var selectedBytes: Int64 {
        var total: Int64 = 0
        for item in selectedItems { total += item.sizeBytes }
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
        selectedIDs = []
        progressLines = ["[启动] 开始扫描主目录…"]
        let result = await LargeFileService.scan(minFileSize: threshold, onProgress: makeProgressCallback())
        items = result.items
        selectedCategory = "全部"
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
        let targets = selectedItems
        guard !targets.isEmpty else { return }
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
