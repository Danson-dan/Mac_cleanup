/**
 * @Author: Danson zheng
 * @Date: 2026-12-19
 * @Description: 重复文件页 —— CleanUp 风格结果页大改版（参照柠檬截图）：
 *               顶部大数字统计（可释放/已选）+ 分类 tabs（全部/音频/视频/文档/图片/压缩包/其他）
 *               + 左组列表（组名/共 N 项/已选 X MB）+ 右侧预览面板（图片缩略图 + 文件清单）
 *               + 智能选择开关（自动勾选每组冗余副本）+ 底部重新扫描/清理选中项。
 *               注意：每组首个为建议保留项；清理走受管恢复区（可还原）。
 */

import SwiftUI
import QuickLook
import MacCleanCore
import MacCleanServices
import RestoreKit

/// 重复文件分类（按扩展名归类，用于 tabs）
enum DuplicateCategory: String, CaseIterable, Identifiable {
    case all = "全部"
    case audio = "音频"
    case video = "视频"
    case document = "文档"
    case image = "图片"
    case archive = "压缩包"
    case other = "其他"

    var id: String { rawValue }

    /// 按扩展名归类
    static func of(fileExtension ext: String) -> DuplicateCategory {
        switch ext.lowercased() {
        case "mp3", "wav", "flac", "aac", "ogg", "m4a", "wma", "aiff", "opus":
            return .audio
        case "mp4", "mov", "mkv", "avi", "flv", "wmv", "webm", "m4v", "mpg", "mpeg", "3gp":
            return .video
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "md", "rtf", "pages", "numbers", "key", "csv", "epub":
            return .document
        case "png", "jpg", "jpeg", "gif", "bmp", "tiff", "tif", "webp", "heic", "heif", "svg", "ico", "raw", "dng", "psd", "ai":
            return .image
        case "zip", "rar", "7z", "tar", "gz", "bz2", "xz", "dmg", "pkg", "iso", "deb", "rpm":
            return .archive
        default:
            return .other
        }
    }
}

struct DuplicatesView: View {

    @State private var viewModel = DuplicatesViewModel()

    var body: some View {
        VStack(spacing: 0) {
            statsBar
            categoryTabs
            Divider().overlay(Theme.divider)
            if viewModel.phase == .ready {
                HStack(spacing: 0) {
                    groupList
                        .frame(width: 340)
                    Divider().overlay(Theme.divider)
                    previewPanel
                }
            } else {
                content
            }
        }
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

    // MARK: - 顶部大数字统计

    private var statsBar: some View {
        HStack(spacing: 28) {
            // 可释放
            VStack(alignment: .leading, spacing: 3) {
                Text("可释放空间")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                Text(ByteSize.humanReadable(viewModel.reclaimableBytes))
                    .font(.system(size: 30, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Color(hex: 0x67E8F9))
            }
            // 已选
            VStack(alignment: .leading, spacing: 3) {
                Text("已选 \(viewModel.selectedFiles.count) 个文件")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                Text(ByteSize.humanReadable(viewModel.selectedBytes))
                    .font(.system(size: 22, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            // 组数
            VStack(alignment: .leading, spacing: 3) {
                Text("重复组")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                Text("\(viewModel.groups.count) 组")
                    .font(.system(size: 22, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            Spacer()
            // 智能选择开关
            Toggle(isOn: Binding(get: { viewModel.smartSelect }, set: { viewModel.setSmartSelect($0) })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("智能选择")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                    Text("自动勾选冗余副本")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(viewModel.phase != .ready)
        }
        .padding(.horizontal, 22)
        .padding(.top, 16)
        .padding(.bottom, 14)
    }

    // MARK: - 分类 tabs

    private var categoryTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DuplicateCategory.allCases) { category in
                    let count = viewModel.groupCount(in: category)
                    Button {
                        viewModel.selectedCategory = category
                    } label: {
                        HStack(spacing: 5) {
                            Text(category.rawValue)
                            Text("\(count)")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.white.opacity(0.12), in: Capsule())
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(viewModel.selectedCategory == category ? .white : Theme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            viewModel.selectedCategory == category ? Color(hex: 0x3B82F6) : Theme.cardFill,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(count == 0 && category != .all)
                }
            }
            .padding(.horizontal, 22)
        }
        .padding(.bottom, 12)
    }

    // MARK: - 左侧组列表

    private var groupList: some View {
        VStack(spacing: 0) {
            HStack {
                Text("重复组（\(viewModel.filteredGroups.count)）")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(viewModel.filteredGroups) { group in
                        GroupRow(
                            group: group,
                            isSelected: viewModel.selectedGroupID == group.id,
                            selectedBytes: viewModel.selectedBytes(in: group)
                        ) {
                            viewModel.selectedGroupID = group.id
                        }
                    }
                }
            }
        }
        .background(Theme.bg)
    }

    // MARK: - 右侧预览面板

    private var previewPanel: some View {
        Group {
            if let group = viewModel.selectedGroup {
                previewContent(group)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "cursorarrow.click")
                        .font(.system(size: 36))
                        .foregroundStyle(Theme.textTertiary)
                    Text("选择左侧的重复组查看预览")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.bg)
    }

    @ViewBuilder
    private func previewContent(_ group: DuplicateGroup) -> some View {
        VStack(spacing: 0) {
            // 组头
            HStack(spacing: 10) {
                Image(systemName: viewModel.icon(for: group))
                    .font(.system(size: 18))
                    .foregroundStyle(Color(hex: 0x60A5FA))
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.files.first?.path.lastPathComponent ?? group.id)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("共 \(group.files.count) 项 · 单文件 \(ByteSize.humanReadable(group.fileSizeBytes)) · 可释放 \(ByteSize.humanReadable(group.reclaimableBytes))")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                Button {
                    viewModel.selectAll(in: group)
                } label: {
                    Text("全选冗余")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider().overlay(Theme.divider)

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(Array(group.files.enumerated()), id: \.element.id) { index, file in
                        PreviewFileRow(
                            file: file,
                            isKeepCandidate: index == 0,
                            isSelected: viewModel.isSelected(file),
                            onToggle: { viewModel.toggle(file) }
                        )
                    }
                }
                .padding(16)
            }
        }
    }

    // MARK: - idle / scanning 态

    @ViewBuilder
    private var content: some View {
        if viewModel.phase == .scanning {
            ScanningView(statusLines: viewModel.progressLines, caption: "范围：桌面 / 文档 / 下载 / 图片 / 影片 / 音乐 · 阈值 1MB")
        } else {
            VStack(spacing: 12) {
                Image(systemName: "square.on.square")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.textTertiary)
                Text("检测常用目录中内容完全相同的文件")
                    .foregroundStyle(Theme.textSecondary)
                Text("范围：桌面 / 文档 / 下载 / 图片 / 影片 / 音乐 · 阈值 1MB")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - 左侧组行

struct GroupRow: View {
    let group: DuplicateGroup
    let isSelected: Bool
    let selectedBytes: Int64
    let onTap: () -> Void

    private var category: DuplicateCategory {
        DuplicateCategory.of(fileExtension: group.files.first?.path.pathExtension ?? "")
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .foregroundStyle(isSelected ? Color(hex: 0x67E8F9) : Theme.textSecondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.files.first?.path.lastPathComponent ?? group.id)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("共 \(group.files.count) 项 · 单文件 \(ByteSize.humanReadable(group.fileSizeBytes))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(ByteSize.humanReadable(group.reclaimableBytes))
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color(hex: 0x67E8F9))
                    if selectedBytes > 0 {
                        Text("已选 \(ByteSize.humanReadable(selectedBytes))")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(isSelected ? Color.white.opacity(0.08) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var icon: String {
        switch category {
        case .audio: return "music.note"
        case .video: return "film"
        case .document: return "doc.text"
        case .image: return "photo"
        case .archive: return "doc.zipper"
        case .other, .all: return "doc"
        }
    }
}

// MARK: - 右侧预览文件行

struct PreviewFileRow: View {
    let file: CleanItem
    let isKeepCandidate: Bool
    let isSelected: Bool
    let onToggle: () -> Void
    @State private var showDetail = false
    @State private var previewURL: URL?

    private var isImage: Bool {
        DuplicateCategory.of(fileExtension: file.path.pathExtension) == .image
    }

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(get: { isSelected }, set: { _ in onToggle() }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(isKeepCandidate)

            if isImage {
                ImageThumb(url: file.path, size: 44)
            } else {
                Image(systemName: "doc")
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 44, height: 44)
                    .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 6))
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(file.path.lastPathComponent)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if isKeepCandidate {
                        Text("建议保留")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color(hex: 0x34D399), in: Capsule())
                    }
                }
                Text(file.path.deletingLastPathComponent().path)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(ByteSize.humanReadable(file.sizeBytes))
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                if let modified = file.modifiedAt {
                    Text(modified.formatted(date: .abbreviated, time: .omitted))
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            // 行内操作：在 Finder 中显示 / 查看详情
            HStack(spacing: 6) {
                RowActionButton(systemName: "folder", helpText: "在 Finder 中显示") {
                    FinderReveal.reveal(file.path)
                }
                RowActionButton(systemName: "info.circle", helpText: "查看详情") {
                    showDetail = true
                }
            }
        }
        .padding(10)
        .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isKeepCandidate ? Color(hex: 0x34D399).opacity(0.4) : Theme.cardStroke, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if file.isDirectory { showDetail = true } else { previewURL = file.path }
        }
        .quickLookPreview($previewURL)
        .sheet(isPresented: $showDetail) { CleanItemDetailSheet(item: file) }
    }
}

// MARK: - 视图模型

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
    var selectedCategory: DuplicateCategory = .all
    var selectedGroupID: String?
    /// 智能选择开关：默认关闭——重复项均为 review 级（需确认），按规则默认不勾选
    var smartSelect: Bool = false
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

    /// 分类过滤后的组
    var filteredGroups: [DuplicateGroup] {
        guard selectedCategory != .all else { return groups }
        return groups.filter { DuplicateCategory.of(fileExtension: $0.files.first?.path.pathExtension ?? "") == selectedCategory }
    }

    /// 当前选中的组
    var selectedGroup: DuplicateGroup? {
        guard let id = selectedGroupID else { return nil }
        return groups.first { $0.id == id }
    }

    /// 某分类的组数
    func groupCount(in category: DuplicateCategory) -> Int {
        guard category != .all else { return groups.count }
        return groups.filter { DuplicateCategory.of(fileExtension: $0.files.first?.path.pathExtension ?? "") == category }.count
    }

    /// 某组的已选字节
    func selectedBytes(in group: DuplicateGroup) -> Int64 {
        var total: Int64 = 0
        for (index, file) in group.files.enumerated() where index > 0 && selectedIDs.contains(file.id) {
            total += file.sizeBytes
        }
        return total
    }

    /// 组图标
    func icon(for group: DuplicateGroup) -> String {
        switch DuplicateCategory.of(fileExtension: group.files.first?.path.pathExtension ?? "") {
        case .audio: return "music.note"
        case .video: return "film"
        case .document: return "doc.text"
        case .image: return "photo"
        case .archive: return "doc.zipper"
        case .other, .all: return "doc"
        }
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
        selectedGroupID = nil
        let service = DuplicateService()
        let roots = enabledScopePaths.isEmpty ? nil : enabledScopePaths.map { URL(fileURLWithPath: $0) }
        groups = await service.scan(roots: roots, minFileSize: 1024 * 1024, onProgress: makeProgressCallback())
        selectedCategory = .all
        selectedGroupID = groups.first?.id
        applySmartSelect()
        phase = .ready
    }

    /// 智能选择：勾选每组除保留项外的所有副本
    private func applySmartSelect() {
        guard smartSelect else { selectedIDs = []; return }
        selectedIDs = []
        for group in groups {
            for (index, file) in group.files.enumerated() where index > 0 {
                selectedIDs.insert(file.id)
            }
        }
    }

    /// 切换智能选择开关
    func setSmartSelect(_ on: Bool) {
        smartSelect = on
        applySmartSelect()
    }

    /// 全选某组的冗余副本
    func selectAll(in group: DuplicateGroup) {
        for (index, file) in group.files.enumerated() where index > 0 {
            selectedIDs.insert(file.id)
        }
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
            if selectedGroupID == nil { selectedGroupID = groups.first?.id }
            phase = .done
            showResultAlert = true
        }
    }
}
