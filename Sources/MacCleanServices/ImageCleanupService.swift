/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 图片管理服务 —— 相似图片聚类（dHash + 汉明距离 union-find）与截图收集。
 *               相似图每组给出保留建议（修改时间最早者保留）。
 */

import Foundation
import MacCleanCore
import ScannerKit
import HashKit
import os

/// 相似图片组
public struct SimilarImageGroup: Identifiable, Sendable {
    /// 组 id
    public let id: String
    /// 组内图片（第 0 个为建议保留项）
    public let images: [CleanItem]
    /// 可释放大小（保留一张，删其余）
    public var reclaimableBytes: Int64 {
        images.dropFirst().reduce(Int64(0)) { $0 + $1.sizeBytes }
    }

    public init(id: String, images: [CleanItem]) {
        self.id = id
        self.images = images
    }
}

/// 图片管理服务
public final class ImageCleanupService: @unchecked Sendable {

    /// 图片扩展名
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "bmp"]
    /// 截图文件名前缀（Finder 截图命名 + 常见截图工具）
    static let screenshotPrefixes = ["screenshot", "cleanshot", "screen shot", "截屏", "clean shot"]
    /// 扫描根目录
    static let scanRoots = [
        NSHomeDirectory() + "/Desktop",
        NSHomeDirectory() + "/Documents",
        NSHomeDirectory() + "/Downloads",
        NSHomeDirectory() + "/Pictures"
    ]

    public init() {}

    /// 扫描相似图片组
    /// - Parameters:
    ///   - hammingThreshold: 汉明距离阈值（默认 8/64，越小越严格）
    ///   - onProgress: 进度回调（中文行：收集/感知哈希计数）
    public func scanSimilarImages(
        hammingThreshold: Int = 8,
        roots: [String]? = nil,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async -> [SimilarImageGroup] {
        let startTime = Date()
        MacLog.service.infoPub("[图片管理] 开始相似图片扫描（汉明阈值 \(hammingThreshold)）")

        // 1. 收集图片文件（排除截图，截图走独立通道）
        onProgress?("[收集] 扫描图片目录…")
        let images = await collectImages(roots: roots ?? Self.scanRoots, excludeScreenshots: true)
        guard images.count >= 2 else {
            MacLog.service.infoPub("[图片管理] 图片数量不足，结束")
            return []
        }
        MacLog.service.debugPub("[图片管理] 收集图片 \(images.count) 张")
        onProgress?("[收集] 完成：共 \(images.count) 张图片")

        // 2. 并发计算 dHash（哈希失败的剔除）
        onProgress?("[感知哈希] 开始计算…")
        var hashed: [(CleanItem, UInt64)] = []
        let counter = ProgressCounter(label: "感知哈希", total: images.count, onProgress: onProgress)
        await withTaskGroup(of: (CleanItem, UInt64?).self) { group in
            var batch: [CleanItem] = []
            for image in images {
                batch.append(image)
                if batch.count >= 8 {
                    for item in batch { group.addTask(priority: .utility) { (item, ImageHasher.dHash64(of: item.path)) } }
                    batch.removeAll()
                }
            }
            for item in batch { group.addTask(priority: .utility) { (item, ImageHasher.dHash64(of: item.path)) } }
            for await (item, hash) in group {
                if let hash { hashed.append((item, hash)) }
                counter.increment()
            }
        }
        MacLog.service.debugPub("[图片管理] dHash 计算完成 \(hashed.count) 张")
        onProgress?("[感知哈希] 完成，开始聚类")

        // 3. 汉明距离聚类（union-find）
        let clusters = clusterByHamming(hashed, threshold: hammingThreshold)

        // 4. 组装结果（组内 ≥2 张才有意义）
        var groups: [SimilarImageGroup] = []
        for cluster in clusters where cluster.count >= 2 {
            // 先拆元组再排序（tuple 元素与 sorted(by:) 重载推断不友好）
            let sorted = cluster
                .map { $0.0 }
                .sorted { ($0.modifiedAt ?? .distantPast) < ($1.modifiedAt ?? .distantPast) }
            let items = sorted.map { item in
                CleanItem(
                    path: item.path, displayName: item.displayName, sizeBytes: item.sizeBytes,
                    isDirectory: false, safety: .review, source: .similarImage,
                    groupID: nil, note: nil, modifiedAt: item.modifiedAt
                )
            }
            groups.append(SimilarImageGroup(id: items[0].id, images: items))
        }
        groups.sort { $0.reclaimableBytes > $1.reclaimableBytes }

        let reclaimable = groups.reduce(Int64(0)) { $0 + $1.reclaimableBytes }
        MacLog.service.infoPub("[图片管理] 相似图扫描完成：\(groups.count) 组，可释放 \(ByteSize.humanReadable(reclaimable))，耗时 \(String(format: "%.1f", Date().timeIntervalSince(startTime))) 秒")
        return groups
    }

    /// 收集截图文件（按文件名模式）
    /// - Parameter onProgress: 进度回调（中文行）
    public func scanScreenshots(roots: [String]? = nil, onProgress: (@Sendable (String) -> Void)? = nil) async -> [CleanItem] {
        let startTime = Date()
        onProgress?("[收集] 扫描截图…")
        let screenshots = await collectImages(roots: roots ?? Self.scanRoots, excludeScreenshots: false, screenshotsOnly: true)
        onProgress?("[收集] 完成：\(screenshots.count) 张截图")
        MacLog.service.infoPub("[图片管理] 截图收集完成：\(screenshots.count) 张，耗时 \(String(format: "%.1f", Date().timeIntervalSince(startTime))) 秒")
        return screenshots.sorted { ($0.modifiedAt ?? .distantPast) > ($1.modifiedAt ?? .distantPast) }
    }

    // MARK: - 内部实现

    /// 收集图片文件（roots 可参数化，缩小范围提速）
    private func collectImages(roots: [String], excludeScreenshots: Bool, screenshotsOnly: Bool = false) async -> [CleanItem] {
        var items: [CleanItem] = []
        await withTaskGroup(of: [CleanItem].self) { group in
            for root in roots {
                group.addTask {
                    let scanner = DirectoryScanner(root: URL(fileURLWithPath: root), minFileSize: 100 * 1024, progressInterval: 800, useCache: true)
                    var found: [CleanItem] = []
                    for await event in scanner.scan() {
                        if case .found(let record) = event, record.isRegularFile {
                            let ext = record.path.pathExtension.lowercased()
                            guard Self.imageExtensions.contains(ext) else { continue }
                            let nameLower = record.path.lastPathComponent.lowercased()
                            let isScreenshot = Self.screenshotPrefixes.contains { nameLower.hasPrefix($0) }
                            if screenshotsOnly {
                                if isScreenshot {
                                    found.append(CleanItem(
                                        path: record.path, displayName: record.path.lastPathComponent,
                                        sizeBytes: record.sizeBytes, isDirectory: false,
                                        safety: .safe, source: .screenshot, groupID: "截图",
                                        note: "截图", modifiedAt: record.modifiedAt
                                    ))
                                }
                            } else if excludeScreenshots, !isScreenshot {
                                found.append(CleanItem(
                                    path: record.path, displayName: record.path.lastPathComponent,
                                    sizeBytes: record.sizeBytes, isDirectory: false,
                                    safety: .review, source: .similarImage,
                                    modifiedAt: record.modifiedAt
                                ))
                            } else if !excludeScreenshots, !screenshotsOnly {
                                found.append(CleanItem(
                                    path: record.path, displayName: record.path.lastPathComponent,
                                    sizeBytes: record.sizeBytes, isDirectory: false,
                                    safety: .review, source: .similarImage,
                                    modifiedAt: record.modifiedAt
                                ))
                            }
                        }
                    }
                    return found
                }
            }
            for await chunk in group {
                items.append(contentsOf: chunk)
            }
        }
        return items
    }

    /// 汉明距离聚类（union-find）
    func clusterByHamming(_ hashed: [(CleanItem, UInt64)], threshold: Int) -> [[(CleanItem, UInt64)]] {
        let count = hashed.count
        var parent = Array(0..<count)
        func find(_ x: Int) -> Int {
            var root = x
            while parent[root] != root { root = parent[root] }
            // 路径压缩
            var node = x
            while parent[node] != node {
                let next = parent[node]
                parent[node] = root
                node = next
            }
            return root
        }
        func union(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[ra] = rb }
        }

        // O(n²) 两两比较 —— 图片数量通常数百到数千，可接受；超大规模可加 LSH 优化
        for i in 0..<count {
            for j in (i + 1)..<count {
                if ImageHasher.hammingDistance(hashed[i].1, hashed[j].1) <= threshold {
                    union(i, j)
                }
            }
        }

        var clusters: [Int: [(CleanItem, UInt64)]] = [:]
        for index in 0..<count {
            clusters[find(index), default: []].append(hashed[index])
        }
        return Array(clusters.values)
    }
}
