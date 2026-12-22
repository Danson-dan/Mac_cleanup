/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 应用卸载页 —— 左侧应用列表（带图标与运行状态），右侧残留扫描与卸载流程。
 *               safe 级残留默认勾选，review 级默认不勾；Preferences 删除前自动备份。
 */

import SwiftUI
import QuickLook
import AppKit
import MacCleanCore
import MacCleanServices
import RestoreKit
import ScannerKit
import UninstallKit

struct UninstallView: View {

    @State private var viewModel = UninstallViewModel()
    @State private var detailItem: CleanItem?

    var body: some View {
        HStack(spacing: 0) {
            appList
                .frame(width: 290)
            Rectangle()
                .fill(Theme.divider)
                .frame(width: 1)
            detailPane
        }

        .confirmationDialog(
            "确认卸载 \(viewModel.selectedApp?.displayName ?? "")",
            isPresented: $viewModel.showConfirm,
            titleVisibility: .visible
        ) {
            Button("卸载并清理残留（可还原）", role: .destructive) { viewModel.startUninstall() }
            Button("取消", role: .cancel) {}
        } message: {
            Text(viewModel.includeBundle
                ? "应用本体 + \(viewModel.selectedLeftovers.count) 项残留将移入恢复区，保留 30 天可还原"
                : "仅清理 \(viewModel.selectedLeftovers.count) 项残留（应用本体保留），保留 30 天可还原")
        }
        .alert("卸载完成", isPresented: $viewModel.showResultAlert) {
            Button("好的") { Task { await viewModel.loadApps() } }
        } message: {
            Text(viewModel.resultSummary)
        }
        .onChange(of: viewModel.selectedApp) { _, newApp in
            // 选中即清空上一应用残留并自动扫描新应用
            if let app = newApp {
                viewModel.selectApp(app)
            }
        }
        .sheet(item: $detailItem) { CleanItemDetailSheet(item: $0) }
    }

    // MARK: - 应用列表

    private var appList: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                TextField("搜索应用", text: $viewModel.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 9))
            .padding(.horizontal, 12)
            .padding(.top, 12)

            List(viewModel.filteredApps, selection: $viewModel.selectedApp) { app in
                AppListRow(app: app, isRunning: viewModel.isRunning(app))
                    .tag(app)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .overlay {
                if viewModel.isLoadingApps {
                    ProgressView("正在发现应用…")
                } else if viewModel.filteredApps.isEmpty {
                    Text("没有匹配的应用")
                        .foregroundStyle(.secondary)
                }
            }
            .task { await viewModel.loadApps() }
        }
    }

    // MARK: - 右侧详情

    @ViewBuilder
    private var detailPane: some View {
        if let app = viewModel.selectedApp {
            appDetail(app)
        } else {
            VStack(spacing: 12) {
                Image(systemName: "shippingbox")
                    .font(.system(size: 48))
                    .foregroundStyle(.tertiary)
                Text("选择一个应用开始卸载")
                    .foregroundStyle(.secondary)
                Text("扫描所有残留：Application Support / Caches / Preferences / LaunchAgents 等 20 个位置")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 应用详情与残留列表
    private func appDetail(_ app: InstalledApp) -> some View {
        VStack(spacing: 0) {
            // 应用信息头
            HStack(spacing: 14) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path.path))
                    .resizable()
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(app.displayName).font(.title3.bold())
                        if app.isSystem {
                            SafetyBadge(safety: .danger)
                            Text("系统应用不可卸载").font(.caption).foregroundStyle(.secondary)
                        }
                        if viewModel.isRunning(app) {
                            Text("运行中").font(.caption).foregroundStyle(.orange)
                        }
                    }
                    Text(app.bundleID).font(.caption).foregroundStyle(.secondary)
                    Text(app.path.path).font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Button(viewModel.leftovers.isEmpty ? "扫描残留" : "重新扫描残留") { Task { await viewModel.scanLeftovers(for: app) } }
                    .buttonStyle(.borderedProminent)
                Button(viewModel.uninstallButtonTitle) { viewModel.showConfirm = viewModel.canUninstall(app) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!viewModel.canUninstall(app))
            }
            .padding(16)
            Divider()

            // 残留列表
            switch viewModel.phase {
            case .idle, .loadingApps:
                Text("点击\"扫描残留\"开始")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .scanning:
                ProgressView("正在扫描 20 个标准位置…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready:
                leftoverList
            case .uninstalling:
                ProgressView("正在移入恢复区…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .done:
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.green)
                    Text(viewModel.resultSummary)
                    Text("应用已卸载，残留已入恢复站（30 天可还原）")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// 卸载清单（应用本体 + 残留一体化勾选）
    private var leftoverList: some View {
        List {
            // 应用本体（固定必选，不可取消）
            HStack(spacing: 12) {
                Toggle("", isOn: $viewModel.includeBundle)
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .help("勾选则卸载应用本体；不勾选仅清理残留")
                VStack(alignment: .leading, spacing: 2) {
                    Text("应用本体")
                        .foregroundStyle(.white)
                    Text(viewModel.selectedApp?.path.path ?? "")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Text(viewModel.includeBundle ? "将卸载应用" : "仅清残留")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(viewModel.includeBundle ? Color(hex: 0x3B82F6).opacity(0.9) : Color.gray.opacity(0.5), in: Capsule())
                Text(ByteSize.humanReadable(viewModel.bundleSizeBytes))
                    .font(.body.monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(minWidth: 80, alignment: .trailing)
            }
            .padding(.vertical, 4)
            .listRowBackground(Color.white.opacity(0.04))

            ForEach(viewModel.leftovers) { item in
                LeftoverRow(
                    item: item,
                    isSelected: viewModel.selectedLeftoverIDs.contains(item.id),
                    onToggle: { viewModel.toggle(item) }
                )
            }
        }
        .listStyle(.inset)
            .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text("已选 \(viewModel.selectedLeftovers.count) 项残留\(viewModel.includeBundle ? " + 本体" : "") / \(ByteSize.humanReadable(viewModel.selectedBytes + (viewModel.includeBundle ? viewModel.bundleSizeBytes : 0)))")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("全选") { viewModel.selectAll() }
                Button("仅安全项") { viewModel.selectOnlySafe() }
            }
            .padding(10)
            .background(.bar)
        }
    }
}

/// 应用列表行
struct AppListRow: View {
    let app: InstalledApp
    let isRunning: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path.path))
                .resizable()
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(app.displayName)
                        .lineLimit(1)
                    if app.isSystem {
                        Text("系统")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                }
                Text(app.bundleID)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if isRunning {
                Circle().fill(.orange).frame(width: 7, height: 7)
            }
        }
        .padding(.vertical, 1)
    }
}

/// 卸载残留行（点击预览 + Finder 显示 + 勾选）
struct LeftoverRow: View {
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
                Text(item.path.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text(item.path.deletingLastPathComponent().path)
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                if let note = item.note {
                    Text(note).font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            if item.requiresPrivilege {
                Text("需管理员").font(.caption2).foregroundStyle(.orange)
            }
            SafetyBadge(safety: item.safety)
            Text(ByteSize.humanReadable(item.sizeBytes))
                .font(.body.monospacedDigit())
                .frame(minWidth: 80, alignment: .trailing)
            HStack(spacing: 6) {
                RowActionButton(systemName: "folder", helpText: "在 Finder 中显示") {
                    FinderReveal.reveal(item.path)
                }
                RowActionButton(systemName: "info.circle", helpText: "查看详情") {
                    showDetail = true
                }
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            if item.isDirectory { showDetail = true } else { previewURL = item.path }
        }
        .quickLookPreview($previewURL)
        .sheet(isPresented: $showDetail) { CleanItemDetailSheet(item: item) }
    }
}

/// 卸载页视图模型
@Observable
@MainActor
final class UninstallViewModel {

    /// 流程状态
    enum Phase: Equatable {
        case idle, loadingApps, scanning, ready, uninstalling, done
    }

    var apps: [InstalledApp] = []
    var isLoadingApps = false
    var searchText = ""
    var selectedApp: InstalledApp?
    var phase: Phase = .idle
    var leftovers: [CleanItem] = []
    /// 应用本体大小（选中时测量）
    var bundleSizeBytes: Int64 = 0
    /// 是否卸载应用本体（默认不勾选 = 仅清理残留）
    var includeBundle = false
    var selectedLeftoverIDs: Set<String> = []
    var showConfirm = false
    var showResultAlert = false
    var resultSummary = ""

    /// 搜索过滤
    var filteredApps: [InstalledApp] {
        guard !searchText.isEmpty else { return apps }
        let query = searchText.lowercased()
        return apps.filter {
            $0.displayName.lowercased().contains(query) || $0.bundleID.lowercased().contains(query)
        }
    }

    /// 勾选的残留
    var selectedLeftovers: [CleanItem] { leftovers.filter { selectedLeftoverIDs.contains($0.id) } }
    var selectedBytes: Int64 {
        var total: Int64 = 0
        for item in selectedLeftovers { total += item.sizeBytes }
        return total
    }

    /// 卸载按钮文案（随勾选状态变化）
    var uninstallButtonTitle: String {
        guard let app = selectedApp else { return "卸载" }
        if app.isSystem { return "系统应用不可卸载" }
        return includeBundle ? "卸载应用 + 清理残留" : "仅清理残留"
    }

    /// 是否允许卸载
    func canUninstall(_ app: InstalledApp) -> Bool {
        !app.isSystem && phase == .ready
    }

    /// 运行状态检测
    func isRunning(_ app: InstalledApp) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == app.bundleID }
    }

    /// 加载全部应用
    func loadApps() async {
        isLoadingApps = true
        apps = await Task.detached {
            AppDiscoverer.discoverInstalledApps()
        }.value
        isLoadingApps = false
        MacLog.app.infoPub("[卸载页] 应用列表加载完成：\(apps.count) 个")
    }

    /// 选中应用：清空上一个应用的残留数据，并自动扫描新应用的残留（轻量操作，仅 20 个标准位置一级枚举）
    func selectApp(_ app: InstalledApp) {
        selectedApp = app
        leftovers = []
        selectedLeftoverIDs = []
        bundleSizeBytes = 0
        includeBundle = false
        phase = .idle
        Task { await scanLeftovers(for: app) }
    }

    /// 扫描残留（选中应用时自动触发）
    func scanLeftovers(for app: InstalledApp) async {
        phase = .scanning
        // 应用本体大小（并发测量）
        let bundleSize = DirectorySizer.measure(app.path).bytes
        // 边界情况：快速切换应用时丢弃过期结果
        guard selectedApp?.id == app.id else { return }
        bundleSizeBytes = bundleSize
        let service = UninstallService(restoreBin: RestoreBin())
        leftovers = await service.scanLeftovers(for: app)
        guard selectedApp?.id == app.id else { return }
        // 默认勾选 safe 级；review/danger 级需用户确认后才勾选
        selectedLeftoverIDs = Set(leftovers.filter { $0.safety == .safe }.map { $0.id })
        phase = .ready
        MacLog.app.infoPub("[卸载页] 残留扫描完成：\(leftovers.count) 项，默认勾选 \(selectedLeftoverIDs.count) 项")
    }

    /// 勾选切换
    func toggle(_ item: CleanItem) {
        if selectedLeftoverIDs.contains(item.id) {
            selectedLeftoverIDs.remove(item.id)
        } else {
            selectedLeftoverIDs.insert(item.id)
        }
    }

    /// 全选
    func selectAll() {
        selectedLeftoverIDs = Set(leftovers.map { $0.id })
    }

    /// 只选 safe
    func selectOnlySafe() {
        selectedLeftoverIDs = Set(leftovers.filter { $0.safety == .safe }.map { $0.id })
    }

    /// 执行卸载
    func startUninstall() {
        guard let app = selectedApp, !app.isSystem, phase == .ready else { return }
        phase = .uninstalling
        let targets = selectedLeftovers
        let service = UninstallService(restoreBin: RestoreBin())
        Task {
            let result = await service.uninstall(app: app, leftovers: targets)
            resultSummary = "已移入恢复区 \(result.movedCount) 项，释放 \(ByteSize.humanReadable(result.freedBytes))"
            if !result.skippedNotes.isEmpty { resultSummary += "；\(result.skippedNotes.joined(separator: "；"))" }
            phase = .done
            showResultAlert = true
            selectedApp = nil
            leftovers = []
            MacLog.app.infoPub("[卸载页] 卸载完成：\(resultSummary)")
        }
    }
}
