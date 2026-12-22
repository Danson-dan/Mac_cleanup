/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 图片管理页 —— 相似图片聚类 + 截图清理，双 Tab 切换；缩略图异步加载。
 */

import SwiftUI
import QuickLook
import AppKit
import MacCleanCore
import MacCleanServices
import RestoreKit

struct ImagesView: View {

    /// 页面模式
    enum Mode: String, CaseIterable {
        case similar = "相似图片"
        case screenshots = "截图清理"
    }

    @State private var mode: Mode = .similar
    @State private var viewModel = ImagesViewModel()

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            ScopePicker(enabledPaths: $viewModel.enabledScopePaths)
            Divider()
            content
        }
        .navigationTitle("图片管理")
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            Picker("模式", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 220)
    
            Spacer()

            switch viewModel.phase(for: mode) {
            case .idle:
                Button("开始扫描") { Task { await viewModel.load(mode: mode, force: true) } }
                    .buttonStyle(.borderedProminent)
            case .scanning:
                ProgressView().controlSize(.small)
                Text("正在扫描…")
                    .foregroundStyle(.secondary)
            case .ready:
                Text(mode == .similar
                     ? "\(viewModel.similarGroups.count) 组相似，可释放 \(ByteSize.humanReadable(viewModel.similarReclaimable))"
                     : "\(viewModel.screenshots.count) 张截图，共 \(ByteSize.humanReadable(viewModel.screenshotBytes))")
                    .font(.headline)
            case .done:
                Label("已释放 \(ByteSize.humanReadable(viewModel.lastFreedBytes))", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Button("重新扫描") { Task { await viewModel.load(mode: mode, force: true) } }
                    .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .confirmationDialog("确认清理图片", isPresented: $viewModel.showConfirm, titleVisibility: .visible) {
            Button("移入恢复区（可还原）") { viewModel.startClean(mode: mode) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("共 \(viewModel.selectedCount) 张 / \(ByteSize.humanReadable(viewModel.selectedBytes))")
        }
        .alert("清理完成", isPresented: $viewModel.showResultAlert) {
            Button("好的") {}
        } message: {
            Text(viewModel.resultSummary)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.phase(for: mode) {
        case .ready:
            if mode == .similar {
                similarList
            } else {
                screenshotList
            }
        case .scanning:
            ScanningView(statusLines: viewModel.progressLines)
        default:
            VStack(spacing: 12) {
                Image(systemName: mode == .similar ? "photo.stack" : "camera.viewfinder")
                    .font(.system(size: 48))
                    .foregroundStyle(.tertiary)
                Text(mode == .similar ? "感知哈希聚类找出相似照片" : "收集桌面/下载/图片目录中的截图")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 相似图片组列表（网格缩略图）
    private var similarList: some View {
        List {
            ForEach(viewModel.similarGroups) { group in
                Section {
                    HStack(spacing: 14) {
                        ForEach(Array(group.images.enumerated()), id: \.element.id) { index, image in
                            SimilarImageCell(
                                image: image,
                                isKeep: index == 0,
                                isSelected: viewModel.isSelected(image),
                                onToggle: { viewModel.toggle(image) }
                            )
                        }
                    }
                } header: {
                    Text("组 · \(group.images.count) 张 · 可释放 \(ByteSize.humanReadable(group.reclaimableBytes))")
                }
            }
        }
        .listStyle(.inset)
            .scrollContentBackground(.hidden)
    }

    /// 截图列表
    private var screenshotList: some View {
        List {
            ForEach(viewModel.screenshots) { screenshot in
                ScreenshotRow(
                    screenshot: screenshot,
                    isSelected: viewModel.isSelected(screenshot),
                    onToggle: { viewModel.toggle(screenshot) }
                )
            }
        }
        .listStyle(.inset)
            .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button("全选") { viewModel.selectAllScreenshots() }
                Button("全不选") { viewModel.clearSelection() }
                Spacer()
            }
            .padding(10)
            .background(.bar)
        }
    }
}

/// 截图行（点击选择 + Finder 显示 + 详情）
struct ScreenshotRow: View {
    let screenshot: CleanItem
    let isSelected: Bool
    let onToggle: () -> Void
    @State private var showDetail = false
    @State private var previewURL: URL?

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(get: { isSelected }, set: { _ in onToggle() }))
                .toggleStyle(.checkbox).labelsHidden()
            ImageThumb(url: screenshot.path, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(screenshot.displayName).lineLimit(1)
                Text(screenshot.path.deletingLastPathComponent().path)
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let modified = screenshot.modifiedAt {
                Text(modified.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            Text(ByteSize.humanReadable(screenshot.sizeBytes))
                .font(.body.monospacedDigit()).frame(minWidth: 80, alignment: .trailing)
            HStack(spacing: 6) {
                RowActionButton(systemName: "folder", helpText: "在 Finder 中显示") {
                    FinderReveal.reveal(screenshot.path)
                }
                RowActionButton(systemName: "info.circle", helpText: "查看详情") {
                    showDetail = true
                }
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            if screenshot.isDirectory { showDetail = true } else { previewURL = screenshot.path }
        }
        .quickLookPreview($previewURL)
        .sheet(isPresented: $showDetail) { CleanItemDetailSheet(item: screenshot) }
    }
}

/// 相似图片单元格（缩略图 + 勾选 + Finder 显示）
struct SimilarImageCell: View {
    let image: CleanItem
    let isKeep: Bool
    let isSelected: Bool
    let onToggle: () -> Void
    @State private var previewURL: URL?

    var body: some View {
        VStack(spacing: 6) {
            ImageThumb(url: image.path, size: 96)
                .onTapGesture { previewURL = image.path }
                .quickLookPreview($previewURL)
            Toggle(isKeep ? "保留" : "选中", isOn: Binding(get: { isSelected }, set: { _ in onToggle() }))
                .toggleStyle(.checkbox)
                .font(.caption2)
                .disabled(isKeep)
            HStack(spacing: 6) {
                Text(ByteSize.humanReadable(image.sizeBytes))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                RowActionButton(systemName: "folder", helpText: "在 Finder 中显示") {
                    FinderReveal.reveal(image.path)
                }
            }
        }
    }
}

/// 异步缩略图
struct ImageThumb: View {
    let url: URL
    let size: CGFloat
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Color.gray.opacity(0.15)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .task {
            // 缩略图异步生成（不阻塞 UI）
            image = ImageThumbLoader.thumbnail(for: url, maxPixel: Int(size * 2))
        }
    }
}

/// 缩略图加载器
enum ImageThumbLoader {
    static func thumbnail(for url: URL, maxPixel: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}

/// 图片管理页视图模型
@Observable
@MainActor
final class ImagesViewModel {

    enum Phase: Equatable {
        case idle, scanning, ready, done
    }

    /// 已启用的扫描范围（默认全部）
    var enabledScopePaths: Set<String> = Set(ScanScopes.all().map { $0.path })
    var similarGroups: [SimilarImageGroup] = []
    var screenshots: [CleanItem] = []
    var similarPhase: Phase = .idle
    var screenshotPhase: Phase = .idle
    var selectedIDs: Set<String> = []
    var showConfirm = false
    var showResultAlert = false
    var resultSummary = ""
    var lastFreedBytes: Int64 = 0
    /// 扫描进度行（最新在最后，滚动显示）
    var progressLines: [String] = []

    var similarReclaimable: Int64 {
        var total: Int64 = 0
        for group in similarGroups { total += group.reclaimableBytes }
        return total
    }
    var screenshotBytes: Int64 {
        var total: Int64 = 0
        for item in screenshots { total += item.sizeBytes }
        return total
    }
    var selectedCount: Int { selectedIDs.count }
    var selectedBytes: Int64 {
        var all: [CleanItem] = similarGroups.flatMap { Array($0.images.dropFirst()) }
        all.append(contentsOf: screenshots)
        var total: Int64 = 0
        for item in all where selectedIDs.contains(item.id) { total += item.sizeBytes }
        return total
    }

    func phase(for mode: ImagesView.Mode) -> Phase {
        mode == .similar ? similarPhase : screenshotPhase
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

    /// 当前启用范围的路径数组（空集回退默认目录）
    private func currentRoots() -> [String] {
        enabledScopePaths.isEmpty ? ScanScopes.defaults.map { $0.path } : Array(enabledScopePaths)
    }

    /// 加载指定模式的数据
    func load(mode: ImagesView.Mode, force: Bool = false) async {
        if mode == .similar {
            guard force || similarPhase == .idle else { return }
            similarPhase = .scanning
            let service = ImageCleanupService()
            similarGroups = await service.scanSimilarImages(roots: currentRoots(), onProgress: makeProgressCallback())
            selectedIDs = []
            // 默认勾选：每组保留项以外的（配合 UI 保留项禁用勾选）
            similarPhase = .ready
        } else {
            guard force || screenshotPhase == .idle else { return }
            screenshotPhase = .scanning
            let service = ImageCleanupService()
            screenshots = await service.scanScreenshots(roots: currentRoots(), onProgress: makeProgressCallback())
            screenshotPhase = .ready
        }
    }

    /// 全选当前模式可清理项
    func selectAllScreenshots() {
        for item in screenshots { selectedIDs.insert(item.id) }
    }

    func clearSelection() {
        selectedIDs = []
    }

    func toggle(_ item: CleanItem) {
        if selectedIDs.contains(item.id) {
            selectedIDs.remove(item.id)
        } else {
            selectedIDs.insert(item.id)
        }
    }

    func isSelected(_ item: CleanItem) -> Bool {
        selectedIDs.contains(item.id)
    }

    /// 执行清理
    func startClean(mode: ImagesView.Mode) {
        var targets: [CleanItem] = []
        if mode == .similar {
            for group in similarGroups {
                for (index, image) in group.images.enumerated() where index > 0 && selectedIDs.contains(image.id) {
                    targets.append(image)
                }
            }
        } else {
            targets = screenshots.filter { selectedIDs.contains($0.id) }
        }
        guard !targets.isEmpty else { return }

        if mode == .similar { similarPhase = .scanning } else { screenshotPhase = .scanning }
        let service = SystemCleanService(restoreBin: RestoreBin())
        Task {
            let result = await service.clean(items: targets)
            lastFreedBytes = result.freedBytes
            resultSummary = "已移入恢复区 \(result.movedCount) 张，释放 \(ByteSize.humanReadable(result.freedBytes))"
            let deleted = Set(targets.map { $0.id })
            similarGroups = similarGroups.compactMap { group in
                let remaining = group.images.filter { !deleted.contains($0.id) }
                return remaining.count >= 2 ? SimilarImageGroup(id: group.id, images: remaining) : nil
            }
            screenshots.removeAll { deleted.contains($0.id) }
            selectedIDs = []
            if mode == .similar { similarPhase = .done } else { screenshotPhase = .done }
            showResultAlert = true
        }
    }
}
