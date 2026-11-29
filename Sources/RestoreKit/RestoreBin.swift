/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 受管废纸篓（恢复区）—— 产品的核心安全机制。
 *               所有删除操作一律"移动"到 ~/Library/Application Support/MacClean/RestoreBin，
 *               记录清单，保留 30 天，支持单条还原；过期由 purgeExpired 清理。
 *               注意：
 *               1. actor 保证清单读写的串行一致；
 *               2. 跨卷移动回退为"复制+删除"；
 *               3. 目标重名时自动加时间戳后缀，绝不覆盖；
 *               4. 移动前必须通过 ProtectedPaths 校验。
 */

import Foundation
import os
import MacCleanCore

/// 受管废纸篓
public actor RestoreBin {
    /// 清单文件 URL
    private let manifestURL: URL
    /// 恢复区根目录
    private let binDirectory: URL
    /// 内存中的清单（唯一可信数据源，写盘前以它为准）
    private var entries: [RestoreEntry] = []
    /// 保留天数（默认 30 天，可在设置调整后传入）
    public private(set) var retentionDays: Int

    public init(binDirectory: URL = AppDirectories.restoreBin, manifestURL: URL = AppDirectories.restoreManifest, retentionDays: Int = 30) {
        self.binDirectory = binDirectory
        self.manifestURL = manifestURL
        self.retentionDays = retentionDays
    }

    // MARK: - 清单读写

    /// 从磁盘加载清单；文件不存在视为空清单，损坏则归档坏文件后从空开始（记录 fault 日志）
    public func loadManifest() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: manifestURL.path) else {
            MacLog.restore.infoPub("[恢复区] 清单文件不存在，使用空清单：\(manifestURL.path)")
            entries = []
            return
        }
        do {
            let data = try Data(contentsOf: manifestURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            entries = try decoder.decode([RestoreEntry].self, from: data)
            MacLog.restore.infoPub("[恢复区] 清单加载成功，共 \(entries.count) 条记录")
        } catch {
            // 清单损坏：把坏文件挪走留档，从空清单开始，绝不让整个产品不可用
            MacLog.restore.faultPub("[恢复区] 清单解析失败（\(error.localizedDescription)），归档损坏文件并重置为空清单")
            let backupURL = manifestURL.appendingPathExtension("corrupted-\(Int(Date().timeIntervalSince1970))")
            try? fm.moveItem(at: manifestURL, to: backupURL)
            entries = []
        }
    }

    /// 写盘（调用方需已在 actor 内）
    private func saveManifest() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(entries)
        // 原子写入，避免中途崩溃导致清单半截
        try data.write(to: manifestURL, options: .atomic)
        MacLog.restore.debugPub("[恢复区] 清单已写盘，共 \(entries.count) 条记录")
    }

    /// 获取全部条目（按移入时间倒序）
    public func allEntries() -> [RestoreEntry] {
        entries.sorted { $0.movedAt > $1.movedAt }
    }

    /// 当前恢复区总占用（字节）
    public func totalSizeBytes() -> Int64 {
        entries.reduce(0) { $0 + $1.sizeBytes }
    }

    // MARK: - 移入

    /// 把一组路径移入恢复区
    /// - Parameters:
    ///   - items: 要移入的路径
    ///   - kind: 条目类型
    ///   - sourceNote: 来源说明（中文，用于审计）
    /// - Returns: 成功创建的恢复条目
    /// - Throws: 保护区路径直接拒绝；单个文件失败会跳过并记录日志（不中断整批）
    public func moveIn(items: [URL], kind: RestoreEntryKind, sourceNote: String) throws -> [RestoreEntry] {
        try AppDirectories.ensureCreated()
        let fm = FileManager.default
        var created: [RestoreEntry] = []
        MacLog.restore.infoPub("[恢复区] 开始移入 \(items.count) 个项目，来源：\(sourceNote)")

        for item in items {
            // 防线 1：保护区硬拒绝（必须先于存在性检查——即使路径不存在也不放行）
            if let reason = ProtectedPaths.protectionReason(for: item) {
                MacLog.restore.errorPub("[恢复区] 拒绝移动受保护路径：\(item.path)，原因：\(reason)")
                throw MacCleanError.protectedPath(item.path)
            }

            // 边界情况：路径已不存在（并发删除/规则过期），跳过
            guard fm.fileExists(atPath: item.path) else {
                MacLog.restore.infoPub("[恢复区] 跳过不存在的路径：\(item.path)")
                continue
            }

            // 边界情况 3：重名自动加时间戳后缀
            let uniqueName = Self.uniqueName(for: item.lastPathComponent, in: binDirectory)
            let destination = binDirectory.appendingPathComponent(uniqueName)

            do {
                // 跨卷移动：rename 失败则回退"复制 + 删除"
                do {
                    try fm.moveItem(at: item, to: destination)
                } catch {
                    MacLog.restore.debugPub("[恢复区] rename 失败（可能跨卷），回退复制+删除：\(item.path)")
                    try fm.copyItem(at: item, to: destination)
                    try fm.removeItem(at: item)
                }

                let size = Self.pathSizeBytes(destination)
                let entry = RestoreEntry(
                    id: UUID().uuidString,
                    originalPath: item.path,
                    trashPath: destination.path,
                    displayName: item.lastPathComponent,
                    sizeBytes: size,
                    movedAt: Date(),
                    kind: kind,
                    sourceNote: sourceNote
                )
                entries.append(entry)
                created.append(entry)
                MacLog.restore.infoPub("[恢复区] 已移入：\(item.path) → \(destination.path)（\(ByteSize.humanReadable(size))）")
            } catch {
                // 单项失败不中断整批，记录错误继续
                MacLog.restore.errorPub("[恢复区] 移入失败，跳过：\(item.path)，错误：\(error.localizedDescription)")
            }
        }

        try saveManifest()
        MacLog.restore.infoPub("[恢复区] 本批移入完成：成功 \(created.count)/\(items.count)")
        return created
    }

    // MARK: - 复制备份

    /// 把一组路径"复制"进恢复区（原文件留在原位）—— 卸载应用前备份 Preferences plist 用
    /// - Returns: 成功创建的备份条目
    public func copyIn(items: [URL], kind: RestoreEntryKind, sourceNote: String) throws -> [RestoreEntry] {
        try AppDirectories.ensureCreated()
        let fm = FileManager.default
        var created: [RestoreEntry] = []
        MacLog.restore.infoPub("[恢复区] 开始复制备份 \(items.count) 个项目，来源：\(sourceNote)")

        for item in items {
            // 防线 1：保护区硬拒绝
            if let reason = ProtectedPaths.protectionReason(for: item) {
                MacLog.restore.errorPub("[恢复区] 拒绝备份受保护路径：\(item.path)，原因：\(reason)")
                throw MacCleanError.protectedPath(item.path)
            }
            // 边界情况：源文件不存在，跳过
            guard fm.fileExists(atPath: item.path) else {
                MacLog.restore.infoPub("[恢复区] 备份跳过不存在的路径：\(item.path)")
                continue
            }
            do {
                let uniqueName = Self.uniqueName(for: item.lastPathComponent, in: binDirectory)
                let destination = binDirectory.appendingPathComponent(uniqueName)
                try fm.copyItem(at: item, to: destination)
                let entry = RestoreEntry(
                    id: UUID().uuidString,
                    originalPath: item.path,
                    trashPath: destination.path,
                    displayName: item.lastPathComponent,
                    sizeBytes: Self.pathSizeBytes(destination),
                    movedAt: Date(),
                    kind: kind,
                    sourceNote: sourceNote
                )
                entries.append(entry)
                created.append(entry)
                MacLog.restore.debugPub("[恢复区] 备份完成：\(item.path)")
            } catch {
                MacLog.restore.errorPub("[恢复区] 备份失败，跳过：\(item.path)，错误：\(error.localizedDescription)")
            }
        }
        try saveManifest()
        MacLog.restore.infoPub("[恢复区] 备份完成：成功 \(created.count)/\(items.count)")
        return created
    }

    // MARK: - 还原

    /// 按 id 还原条目到原位置
    /// - Throws: 原路径已存在同名项时不覆盖，自动加后缀；父目录不存在则自动重建
    public func restore(entryID: String) throws {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else {
            throw MacCleanError.restoreFailed("恢复区中找不到条目：\(entryID)")
        }
        let entry = entries[index]
        let fm = FileManager.default

        // 边界情况 1：恢复区文件已不在（被用户手动清掉）
        guard fm.fileExists(atPath: entry.trashPath) else {
            // 从清单中剔除死条目，避免永远占用
            entries.remove(at: index)
            try saveManifest()
            MacLog.restore.errorPub("[恢复区] 条目文件已丢失，从清单剔除：\(entry.trashPath)")
            throw MacCleanError.restoreFailed("恢复区文件已被手动删除：\(entry.trashPath)")
        }

        let originalURL = URL(fileURLWithPath: entry.originalPath)
        let parent = originalURL.deletingLastPathComponent()

        // 边界情况 2：原父目录不存在，自动重建
        if !fm.fileExists(atPath: parent.path) {
            MacLog.restore.infoPub("[恢复区] 原父目录不存在，自动重建：\(parent.path)")
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        }

        // 边界情况 3：原位置已有同名项，加后缀不覆盖
        let destination: URL
        if fm.fileExists(atPath: originalURL.path) {
            let newName = Self.uniqueName(for: originalURL.lastPathComponent, in: parent)
            destination = parent.appendingPathComponent(newName)
            MacLog.restore.infoPub("[恢复区] 原位置已有同名项，还原为：\(newName)")
        } else {
            destination = originalURL
        }

        try fm.moveItem(atPath: entry.trashPath, toPath: destination.path)
        entries.remove(at: index)
        try saveManifest()
        MacLog.restore.infoPub("[恢复区] 还原成功：\(entry.trashPath) → \(destination.path)")
    }

    // MARK: - 过期清理

    /// 清理超过保留期的条目（应用启动时调用）
    /// - Returns: 被清理的条目数
    @discardableResult
    public func purgeExpired(now: Date = Date()) throws -> Int {
        let cutoff = now.addingTimeInterval(-Double(retentionDays) * 86400)
        let expired = entries.filter { $0.movedAt < cutoff }
        guard !expired.isEmpty else { return 0 }

        let fm = FileManager.default
        MacLog.restore.infoPub("[恢复区] 开始清理过期条目：\(expired.count) 条（保留期 \(retentionDays) 天）")
        for entry in expired {
            do {
                if fm.fileExists(atPath: entry.trashPath) {
                    try fm.removeItem(atPath: entry.trashPath)
                }
                entries.removeAll { $0.id == entry.id }
                MacLog.restore.debugPub("[恢复区] 过期条目已清理：\(entry.displayName)")
            } catch {
                MacLog.restore.errorPub("[恢复区] 过期条目清理失败，保留记录：\(entry.trashPath)，错误：\(error.localizedDescription)")
            }
        }
        try saveManifest()
        return expired.count
    }

    // MARK: - 工具方法

    /// 在目录内生成不重命的名字（重名时追加时间戳）
    static func uniqueName(for originalName: String, in directory: URL) -> String {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.appendingPathComponent(originalName).path) else {
            return originalName
        }
        let timeStamp = Int(Date().timeIntervalSince1970)
        let base = (originalName as NSString).deletingPathExtension
        let ext = (originalName as NSString).pathExtension
        var candidate = ext.isEmpty ? "\(base)-\(timeStamp)" : "\(base)-\(timeStamp).\(ext)"
        // 极端情况：连时间戳都重复（同秒移动两次同名文件），再追加随机数
        while fm.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
            candidate = "\(candidate)-\(Int.random(in: 100...999))"
        }
        return candidate
    }

    /// 计算路径大小（文件直接取属性，目录递归累加；失败按 0 处理并记日志）
    static func pathSizeBytes(_ url: URL) -> Int64 {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }
        if !isDirectory.boolValue {
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            return (attrs?[.size] as? Int64) ?? 0
        }
        var total: Int64 = 0
        let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
        while let next = enumerator?.nextObject() as? URL {
            let values = try? next.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }
}
