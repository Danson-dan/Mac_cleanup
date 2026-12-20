/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 重复文件检测服务 —— 三阶段管线（Czkawka 思路）：
 *               1. 按文件大小分组（零 IO 成本）；
 *               2. 同尺寸组做部分指纹预筛（首尾 64KB）；
 *               3. 幸存者全量哈希精确判定。
 *               每组给出保留建议：优先保留不在废纸篓、修改时间最早的文件。
 */

import Foundation
import MacCleanCore
import ScannerKit
import HashKit
import os

/// 重复文件组
public struct DuplicateGroup: Identifiable, Sendable {
    /// 组 id（全量哈希前 16 位）
    public let id: String
    /// 组内文件（第 0 个为建议保留项）
    public let files: [CleanItem]
    /// 单文件大小（组内全部相同）
    public var fileSizeBytes: Int64 { files.first?.sizeBytes ?? 0 }
    /// 可释放大小（保留一个，删其余）
    public var reclaimableBytes: Int64 { fileSizeBytes * Int64(max(0, files.count - 1)) }

    public init(id: String, files: [CleanItem]) {
        self.id = id
        self.files = files
    }
}

/// 重复文件服务
public final class DuplicateService: @unchecked Sendable {

    public init() {}

    /// 扫描重复文件
    /// - Parameters:
    ///   - roots: 扫描根目录（默认常用用户目录）
    ///   - minFileSize: 最小文件大小（默认 1MB，太小的重复意义不大）
    ///   - onProgress: 三阶段进度回调（中文行，UI 滚动显示）
    public func scan(
        roots: [URL]? = nil,
        minFileSize: Int64 = 1024 * 1024,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async -> [DuplicateGroup] {
        let startTime = Date()
        let scanRoots = (roots?.isEmpty == false) ? roots! : [
            URL(fileURLWithPath: NSHomeDirectory() + "/Desktop"),
            URL(fileURLWithPath: NSHomeDirectory() + "/Documents"),
            URL(fileURLWithPath: NSHomeDirectory() + "/Downloads"),
            URL(fileURLWithPath: NSHomeDirectory() + "/Pictures"),
            URL(fileURLWithPath: NSHomeDirectory() + "/Movies"),
            URL(fileURLWithPath: NSHomeDirectory() + "/Music")
        ]
        MacLog.service.infoPub("[重复文件] 开始三阶段扫描：\(scanRoots.count) 个根目录，阈值 \(ByteSize.humanReadable(minFileSize))")

        // 加载哈希缓存（重复扫描时跳过未变更文件的哈希计算，对齐 Czkawka use_prehash_cache）
        let hashCache = SharedHashCache.shared
        hashCache.load()

        // 阶段 0：收集文件记录（多根并发）
        onProgress?("[收集] 扫描常用目录…")
        var records: [FileRecord] = []
        await withTaskGroup(of: [FileRecord].self) { group in
            for root in scanRoots {
                group.addTask {
                    let scanner = DirectoryScanner(root: root, minFileSize: minFileSize, progressInterval: 400, useCache: true)
                    var found: [FileRecord] = []
                    for await event in scanner.scan() {
                        switch event {
                        case .found(let record):
                            if record.isRegularFile { found.append(record) }
                        case .progress(let scanned, _, let path):
                            // 实时转发进度（收集阶段也会滚动，不再像卡死）
                            onProgress?("[收集] 已遍历 \(scanned) 项 · \(path)")
                        case .finished:
                            break
                        }
                    }
                    return found
                }
            }
            for await chunk in group {
                records.append(contentsOf: chunk)
            }
        }
        MacLog.service.debugPub("[重复文件] 阶段 0 完成：\(records.count) 个文件")
        onProgress?("[收集] 完成：共 \(records.count) 个文件")

        // 阶段 1：按大小分组（零 IO）
        let sizeGroups = Dictionary(grouping: records) { $0.sizeBytes }.filter { $0.value.count >= 2 }
        let sizeCandidates = sizeGroups.values.flatMap { $0 }
        MacLog.service.debugPub("[重复文件] 阶段 1 完成：同尺寸组 \(sizeGroups.count) 个，候选 \(sizeCandidates.count) 个")
        onProgress?("[尺寸分组] 同尺寸候选 \(sizeCandidates.count) 个")

        // 阶段 2：部分指纹预筛
        onProgress?("[部分指纹] 开始计算…")
        let partialGroups = await hashGroup(sizeCandidates, hasher: FileHasher.partialFingerprint, progressLabel: "部分指纹", cache: hashCache, onProgress: onProgress)
        let partialCandidates = partialGroups.filter { $0.value.count >= 2 }.values.flatMap { $0 }
        MacLog.service.debugPub("[重复文件] 阶段 2 完成：部分指纹后候选 \(partialCandidates.count) 个")
        onProgress?("[部分指纹] 剩余候选 \(partialCandidates.count) 个")

        // 阶段 3：全量哈希精确判定
        onProgress?("[全量哈希] 开始计算…")
        let fullGroups = await hashGroup(partialCandidates, hasher: FileHasher.fullHash, progressLabel: "全量哈希", cache: hashCache, onProgress: onProgress)
        var groups: [DuplicateGroup] = []
        for (hash, rawGroupRecords) in fullGroups where rawGroupRecords.count >= 2 {
            // 逐字节终验（fdupes 的 cmp 阶段）：全量哈希命中后，确认与组内首个文件逐字节相同，
            // 杜绝任何哈希碰撞导致的误判。小文件（< 32MB）逐字节确认；超大文件信任 SHA256（碰撞概率 2^-128，
            // 且逐字节读大文件 IO 代价高），在速度与准确性间取平衡。
            let sortedRecords = rawGroupRecords.sorted { isBetterKeep($0, than: $1) }
            let reference = sortedRecords[0]
            let verifyBytes = reference.sizeBytes < 32 * 1024 * 1024
            let confirmed: [FileRecord]
            if verifyBytes {
                confirmed = sortedRecords.filter { FileHasher.areByteIdentical($0.path, reference.path) }
            } else {
                confirmed = sortedRecords
            }
            guard confirmed.count >= 2 else {
                MacLog.service.debugPub("[重复文件] 哈希命中但逐字节确认后不足 2 个，剔除（防碰撞）：\(reference.path.path)")
                continue
            }
            let items = confirmed
                .map { record in
                    CleanItem(
                        path: record.path,
                        displayName: record.path.lastPathComponent,
                        sizeBytes: record.sizeBytes,
                        isDirectory: false,
                        safety: .review,
                        source: .duplicate,
                        groupID: String(hash.prefix(16)),
                        note: nil,
                        modifiedAt: record.modifiedAt
                    )
                }
            groups.append(DuplicateGroup(id: String(hash.prefix(16)), files: Array(items)))
        }
        groups.sort { $0.reclaimableBytes > $1.reclaimableBytes }

        let reclaimable = groups.reduce(Int64(0)) { $0 + $1.reclaimableBytes }
        let elapsed = Date().timeIntervalSince(startTime)
        MacLog.service.infoPub("[重复文件] 完成：\(groups.count) 组，可释放 \(ByteSize.humanReadable(reclaimable))，耗时 \(String(format: "%.1f", elapsed)) 秒")
        // 写回哈希缓存（供下次扫描复用）
        hashCache.save()
        return groups
    }

    /// 通用哈希分组（并发计算 + 分组 + 进度计数；哈希失败的记录剔除）
    /// - Parameter cache: 哈希缓存（nil = 不缓存）；命中 mtime/size 未变的文件直接复用哈希，跳过读文件
    private func hashGroup(
        _ records: [FileRecord],
        hasher: @escaping @Sendable (URL) -> String?,
        progressLabel: String,
        cache: HashCache? = nil,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async -> [String: [FileRecord]] {
        var hashMap: [String: [FileRecord]] = [:]
        // 并发计数器（定期回调进度行）
        let counter = ProgressCounter(label: progressLabel, total: records.count, onProgress: onProgress)

        // 带缓存的哈希计算：先查缓存（mtime/size 未变则复用），否则计算并写缓存
        @Sendable func computeCached(_ record: FileRecord) -> String? {
            if let cache, let cached = cache.hash(for: record.path, mtime: record.modifiedAt, size: record.sizeBytes) {
                return cached
            }
            guard let computed = hasher(record.path) else { return nil }
            cache?.store(path: record.path, mtime: record.modifiedAt, size: record.sizeBytes, hash: computed)
            return computed
        }

        await withTaskGroup(of: (FileRecord, String?).self) { group in
            var batch: [FileRecord] = []
            for record in records {
                batch.append(record)
                if batch.count >= 8 {
                    for record in batch { group.addTask(priority: .utility) { (record, computeCached(record)) } }
                    batch.removeAll()
                }
            }
            for record in batch { group.addTask(priority: .utility) { (record, computeCached(record)) } }
            for await (record, hash) in group {
                if let hash { hashMap[hash, default: []].append(record) }
                counter.increment()
            }
        }
        return hashMap
    }

    /// 保留建议评分（多维，越该保留分越高）：
    /// 1. 位置优先级：文档(6) > 图片/影片/音乐(5) > 主目录其他(4) > 桌面(3) > 下载(2) > 缓存/临时(1) > 废纸篓(0)
    ///    —— 临时/下载副本优先删，真正的文件优先留。
    /// 2. 路径越短越好（少嵌套，更像"主文件"）。
    /// 3. 修改时间越早越好（原始文件）。
    func keepScore(_ record: FileRecord) -> (location: Int, depth: Int, mtime: Date) {
        let path = record.path.path
        let home = NSHomeDirectory()
        let location: Int
        if path.contains("/.Trash/") {
            location = 0
        } else if path.hasPrefix(home + "/Library/Caches/") || path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/") {
            location = 1
        } else if path.hasPrefix(home + "/Downloads") {
            location = 2
        } else if path.hasPrefix(home + "/Desktop") {
            location = 3
        } else if path.hasPrefix(home + "/Documents") {
            location = 6
        } else if path.hasPrefix(home + "/Pictures") || path.hasPrefix(home + "/Movies") || path.hasPrefix(home + "/Music") {
            location = 5
        } else if path.hasPrefix(home) {
            location = 4
        } else {
            location = 3
        }
        let depth = path.split(separator: "/").count
        return (location, depth, record.modifiedAt ?? .distantPast)
    }

    /// 保留建议排序：位置优先 > 路径短 > 时间早
    private func isBetterKeep(_ a: FileRecord, than b: FileRecord) -> Bool {
        let sa = keepScore(a), sb = keepScore(b)
        if sa.location != sb.location { return sa.location > sb.location }
        if sa.depth != sb.depth { return sa.depth < sb.depth }
        return sa.mtime < sb.mtime
    }
}
