/**
 * @Author: Danson zheng
 * @Date: 2026-12-11
 * @Description: 空间分析服务 —— 扫描目录并构建「体积树」，自底向上累加每个目录的占用，
 *               同时按文件扩展名聚合出分类占比（视频/音频/图片/文档/压缩包/开发/应用/其他）。
 *               设计要点：
 *               1. 复用 ScannerKit.DirectoryScanner（元数据级遍历，不读文件内容，自动跳过符号链接与 iCloud 占位）；
 *               2. 用「父路径 -> 子节点」字典在流式消费过程中增量建树，避免一次性持有全量文件；
 *               3. 根目录大小对齐 DiskOverview.totalCapacity - free（真实磁盘占用），树内体积仅作分布参考；
 *               4. 支持 ScopePicker 传入多根目录，聚合为一份结果。
 */

import Foundation
import os
import MacCleanCore
import ScannerKit

/// 空间分类（按扩展名归类，用于占比条与图例）
public enum SpaceCategory: String, CaseIterable, Sendable, Identifiable {
    case video = "视频"
    case audio = "音频"
    case image = "图片"
    case document = "文档"
    case archive = "压缩包"
    case development = "开发"
    case application = "应用"
    case other = "其他"

    public var id: String { rawValue }

    /// 分类强调色（与 Theme 模块配色风格一致）
    public var colorHex: UInt32 {
        switch self {
        case .video: return 0xF472B6      // 粉
        case .audio: return 0xA78BFA      // 紫
        case .image: return 0x34D399      // 绿
        case .document: return 0x60A5FA   // 蓝
        case .archive: return 0xFBBF24    // 黄
        case .development: return 0x22D3EE// 青
        case .application: return 0xFB923C// 橙
        case .other: return 0x94A3B8      // 灰
        }
    }

    /// 按扩展名归类（小写匹配，未知归 other）
    public static func of(fileExtension: String) -> SpaceCategory {
        switch fileExtension.lowercased() {
        case "mp4", "mov", "mkv", "avi", "flv", "wmv", "webm", "m4v", "mpg", "mpeg", "3gp":
            return .video
        case "mp3", "wav", "flac", "aac", "ogg", "m4a", "wma", "aiff", "opus":
            return .audio
        case "png", "jpg", "jpeg", "gif", "bmp", "tiff", "tif", "webp", "heic", "heif", "svg", "ico", "raw", "dng", "psd", "ai":
            return .image
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "md", "rtf", "pages", "numbers", "key", "csv", "epub":
            return .document
        case "zip", "rar", "7z", "tar", "gz", "bz2", "xz", "dmg", "pkg", "iso", "deb", "rpm":
            return .archive
        case "swift", "py", "js", "ts", "tsx", "jsx", "java", "kt", "go", "rs", "c", "cpp", "h", "hpp", "rb", "php", "sh", "json", "yaml", "yml", "xml", "html", "css", "sql", "lock", "toml":
            return .development
        case "app", "framework", "bundle", "plugin", "dylib", "so", "bin", "exe":
            return .application
        default:
            return .other
        }
    }
}

/// 单个分类的体积统计
public struct SpaceCategoryStat: Identifiable, Sendable, Equatable {
    public var id: SpaceCategory { category }
    public let category: SpaceCategory
    public let bytes: Int64

    public init(category: SpaceCategory, bytes: Int64) {
        self.category = category
        self.bytes = bytes
    }
}

/// 空间树节点（目录或文件），体积已自底向上累加
public struct SpaceNode: Identifiable, Sendable, Equatable {
    public var id: String { path.standardizedFileURL.path(percentEncoded: false) }
    public let path: URL
    /// 自身及所有后代常规文件累计字节（目录=子树合计，文件=自身大小）
    public var bytes: Int64
    /// 是否目录
    public let isDirectory: Bool
    /// 直接子节点（仅目录有；按 bytes 降序）
    public var children: [SpaceNode]

    public init(path: URL, bytes: Int64, isDirectory: Bool, children: [SpaceNode] = []) {
        self.path = path
        self.bytes = bytes
        self.isDirectory = isDirectory
        self.children = children
    }

    /// 显示名（末段路径）
    public var name: String { path.lastPathComponent }

    /// 当前节点下（含后代）的分类聚合
    public func categoryStats() -> [SpaceCategoryStat] {
        var totals: [SpaceCategory: Int64] = [:]
        accumulateCategories(into: &totals)
        return SpaceCategory.allCases
            .map { SpaceCategoryStat(category: $0, bytes: totals[$0] ?? 0) }
            .filter { $0.bytes > 0 }
            .sorted { $0.bytes > $1.bytes }
    }

    func accumulateCategories(into totals: inout [SpaceCategory: Int64]) {
        if isDirectory {
            for child in children { child.accumulateCategories(into: &totals) }
        } else {
            let cat = SpaceCategory.of(fileExtension: path.pathExtension)
            totals[cat, default: 0] += bytes
        }
    }
}

/// 空间分析结果
public struct SpaceAnalysisResult: Sendable {
    /// 各扫描根目录的体积树（目录，已累加）
    public let roots: [SpaceNode]
    /// 磁盘总容量（字节，来自 DiskOverview）
    public let totalCapacityBytes: Int64
    /// 磁盘可用（字节）
    public let freeBytes: Int64
    /// 扫描耗时（秒）
    public let elapsedSeconds: Double
    /// 遍历条目数
    public let pathsScanned: Int

    public init(roots: [SpaceNode], totalCapacityBytes: Int64, freeBytes: Int64, elapsedSeconds: Double, pathsScanned: Int) {
        self.roots = roots
        self.totalCapacityBytes = totalCapacityBytes
        self.freeBytes = freeBytes
        self.elapsedSeconds = elapsedSeconds
        self.pathsScanned = pathsScanned
    }

    /// 已用空间（总容量 - 可用）
    public var usedBytes: Int64 { max(totalCapacityBytes - freeBytes, 0) }

    /// 跨所有根目录的分类聚合
    public var categoryStats: [SpaceCategoryStat] {
        var totals: [SpaceCategory: Int64] = [:]
        for root in roots { root.accumulateCategories(into: &totals) }
        return SpaceCategory.allCases
            .map { SpaceCategoryStat(category: $0, bytes: totals[$0] ?? 0) }
            .filter { $0.bytes > 0 }
            .sorted { $0.bytes > $1.bytes }
    }
}

/// 空间分析服务
public enum SpaceAnalysisService {

    /// 扫描多个根目录，返回体积树 + 分类占比
    /// - Parameters:
    ///   - rootPaths: 扫描根目录绝对路径（通常来自 ScanScopes）
    ///   - onProgress: 进度回调（当前遍历路径），UI 滚动显示
    @discardableResult
    public static func analyze(
        rootPaths: [String],
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async -> SpaceAnalysisResult {
        let startTime = Date()
        let disk = DiskOverviewService.load()
        var trees: [String: MutableNode] = [:]      // 目录绝对路径 -> 可变节点
        var topRoots: [MutableNode] = []              // 顶层根节点（保持传入顺序）
        var pathsScanned = 0

        for rootPath in rootPaths {
            let rootURL = URL(fileURLWithPath: rootPath)
            // 边界：根目录不存在则跳过
            guard FileManager.default.fileExists(atPath: rootPath) else {
                MacLog.service.infoPub("[空间分析] 根目录不存在，跳过：\(rootPath)")
                continue
            }
            // 顶层根节点（目录）
            let rootNode = MutableNode(path: rootURL.standardizedFileURL, isDirectory: true)
            trees[rootNode.path.path] = rootNode
            topRoots.append(rootNode)

            let scanner = DirectoryScanner(root: rootURL, minFileSize: nil, includeDirectories: true, useCache: true)
            MacLog.service.infoPub("[空间分析] 开始扫描：\(rootPath)")

            // 进度节流：每累计 400 条回传一次当前路径，避免 UI 刷新过频
            var sinceProgress = 0

            for await event in scanner.scan() {
                switch event {
                case .progress(_, _, let currentPath):
                    pathsScanned += 1
                    sinceProgress += 1
                    if sinceProgress >= 400 {
                        sinceProgress = 0
                        onProgress?(currentPath)
                    }
                case .found(let record):
                    pathsScanned += 1
                    attach(record: record, trees: &trees)
                    sinceProgress += 1
                    if sinceProgress >= 400 {
                        sinceProgress = 0
                        onProgress?(record.path.path)
                    }
                case .finished(let summary):
                    pathsScanned += summary.pathsScanned
                    MacLog.service.infoPub("[空间分析] 根目录扫描完成：\(rootPath)，遍历 \(summary.pathsScanned) 项")
                }
            }
        }

        // 自底向上累加体积（后序遍历）
        let frozenRoots = topRoots.map { Self.freeze($0) }
        let elapsed = Date().timeIntervalSince(startTime)
        MacLog.service.infoPub("[空间分析] 体积树构建完成，顶层根 \(frozenRoots.count) 个，耗时 \(String(format: "%.2f", elapsed)) 秒")
        return SpaceAnalysisResult(
            roots: frozenRoots,
            totalCapacityBytes: disk.totalCapacityBytes,
            freeBytes: disk.freeBytes,
            elapsedSeconds: elapsed,
            pathsScanned: pathsScanned
        )
    }

    // MARK: - 建树辅助

    /// 可变节点（构建期使用，freeze 时转不可变 SpaceNode 并累加体积）
    private final class MutableNode {
        let path: URL
        /// 是否目录（文件记录先到、目录记录后到时会被纠正，故可变）
        var isDirectory: Bool
        var ownBytes: Int64 = 0                 // 自身文件字节（文件节点）
        var childrenDict: [String: MutableNode] = [:]  // 子路径 -> 子节点
        var childOrder: [MutableNode] = []      // 保持插入顺序

        init(path: URL, isDirectory: Bool) {
            self.path = path
            self.isDirectory = isDirectory
        }
    }

    /// 把一条文件/目录记录挂到树上：逐级确保祖先目录节点存在，再把自身登记到父节点
    private static func attach(record: FileRecord, trees: inout [String: MutableNode]) {
        let path = record.path.standardizedFileURL
        let pathKey = path.path
        let parentURL = path.deletingLastPathComponent().standardizedFileURL
        let parentKey = parentURL.path

        // 确保自身节点存在（目录记录可能先于其文件出现）
        let node = trees[pathKey] ?? MutableNode(path: path, isDirectory: record.isRegularFile == false)
        if !record.isRegularFile {
            node.isDirectory = true
        } else {
            node.ownBytes = record.sizeBytes
        }
        trees[pathKey] = node

        // 边界：文件位于根目录之上（不会发生，根已是扫描起点）——保护性跳过
        guard parentKey != pathKey else { return }

        // 确保父目录节点存在
        let parent = trees[parentKey] ?? MutableNode(path: parentURL, isDirectory: true)
        parent.isDirectory = true
        if parent.childrenDict[pathKey] == nil {
            parent.childrenDict[pathKey] = node
            parent.childOrder.append(node)
        }
        trees[parentKey] = parent
    }

    /// 后序遍历：先冻结子节点并累加体积，再生成父节点
    private static func freeze(_ node: MutableNode) -> SpaceNode {
        var childNodes: [SpaceNode] = []
        var total = node.ownBytes
        // 按插入顺序冻结，保证结果稳定
        for child in node.childOrder {
            let frozen = freeze(child)
            total += frozen.bytes
            childNodes.append(frozen)
        }
        // 子节点按体积降序，钻取列表直接可用
        childNodes.sort { $0.bytes > $1.bytes }
        return SpaceNode(path: node.path, bytes: total, isDirectory: node.isDirectory, children: childNodes)
    }
}
