/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 系统垃圾清理编排服务 —— M0 主流程。
 *               扫描：规则加载 → 求值 → 白名单过滤 → 并发测量大小 → 排序输出。
 *               清理：二次防线校验 → 用户域直接入恢复区 / 系统域提权暂存后入恢复区。
 *               注意：清理一律走受管废纸篓，绝不直接 unlink。
 */

import Foundation
import AppKit
import MacCleanCore
import RestoreKit
import RuleKit
import ScannerKit
import os

/// 系统垃圾扫描结果
public struct SystemCleanScanResult: Sendable {
    /// 候选清理项（按大小降序）
    public let items: [CleanItem]
    /// 可回收总字节
    public let totalBytes: Int64
    /// 扫描耗时（秒）
    public let elapsedSeconds: Double
}

/// 清理执行结果
public struct CleanExecutionResult: Sendable {
    /// 尝试清理的条数
    public let attemptedCount: Int
    /// 成功移入恢复区的条数
    public let movedCount: Int
    /// 释放的字节数
    public let freedBytes: Int64
    /// 跳过项说明（中文，含原因）
    public let skippedNotes: [String]
    /// 失败项说明（中文，含原因）
    public let errorNotes: [String]
}

/// 系统垃圾清理服务
public final class SystemCleanService: @unchecked Sendable {

    /// 受管废纸篓
    private let restoreBin: RestoreBin

    public init(restoreBin: RestoreBin) {
        self.restoreBin = restoreBin
    }

    // MARK: - 扫描

    /// 扫描系统垃圾候选
    /// - Parameters:
    ///   - includeReview: 是否包含 review 级候选（danger 级永不进入系统垃圾模块）
    ///   - onProgress: 扫描进度回调（中文行：当前规则/正在测量的路径，UI 滚动显示）
    public func scan(
        includeReview: Bool = true,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async -> SystemCleanScanResult {
        let startTime = Date()
        MacLog.service.infoPub("[系统清理] 开始扫描（含 review 级：\(includeReview ? "是" : "否")）")

        // 1. 规则加载与求值
        let library = RuleLibrary.load()
        let allowedRules = library.rules.filter { includeReview ? $0.safety != .danger : $0.safety == .safe }
        var candidates = await RuleEvaluator.evaluate(rules: allowedRules, onProgress: onProgress)
        onProgress?("[规则] 命中候选 \(candidates.count) 项，开始测量大小")

        // 2. 白名单过滤（用户意愿最高优先级）
        let beforeWhitelist = candidates.count
        candidates = candidates.filter { item in
            if WhitelistManager.isWhitelisted(item) {
                MacLog.service.debugPub("[系统清理] 白名单过滤：\(item.path.path)")
                return false
            }
            return true
        }
        if beforeWhitelist != candidates.count {
            MacLog.service.infoPub("[系统清理] 白名单过滤掉 \(beforeWhitelist - candidates.count) 个候选")
        }

        // 3. 并发测量目录大小（文件已有大小，只需补目录）
        let dirs = candidates.filter { $0.isDirectory }.map { $0.path }
        let sizes = await DirectorySizer.measureAll(dirs, maxConcurrency: 8) { url in
            onProgress?("[测量] \(url.path)")
        }
        let items = candidates.map { candidate in
            if candidate.isDirectory {
                let size = sizes[candidate.path] ?? 0
                return CleanItem(
                    path: candidate.path, displayName: candidate.displayName, sizeBytes: size,
                    isDirectory: true, safety: candidate.safety, source: candidate.source,
                    groupID: candidate.groupID, ruleID: candidate.ruleID, note: candidate.note,
                    modifiedAt: candidate.modifiedAt, requiresPrivilege: candidate.requiresPrivilege,
                    isICloudPlaceholder: candidate.isICloudPlaceholder
                )
            }
            return candidate
        }

        // 4. 按大小降序（最大的最值得先看到）
        let sorted = items.sorted { $0.sizeBytes > $1.sizeBytes }
        let total = sorted.reduce(Int64(0)) { $0 + $1.sizeBytes }
        let elapsed = Date().timeIntervalSince(startTime)
        MacLog.service.infoPub("[系统清理] 扫描完成：\(sorted.count) 个候选，可回收 \(ByteSize.humanReadable(total))，耗时 \(String(format: "%.2f", elapsed)) 秒")
        return SystemCleanScanResult(items: sorted, totalBytes: total, elapsedSeconds: elapsed)
    }

    // MARK: - 清理

    /// 执行清理：全部移入受管废纸篓
    /// - Parameter items: 用户勾选的清理项（UI/CLI 已按安全等级过滤）
    public func clean(items: [CleanItem]) async -> CleanExecutionResult {
        MacLog.service.infoPub("[系统清理] 开始清理 \(items.count) 个项目")
        var skippedNotes: [String] = []
        var errorNotes: [String] = []
        var freedBytes: Int64 = 0
        var movedCount = 0

        // 防线 0：二次过滤（UI 层可能已过滤，这里兜底）
        let finalItems = items.filter { item in
            if ProtectedPaths.protectionReason(for: item.path) != nil {
                skippedNotes.append("系统保护区，拒绝：\(item.path.path)")
                return false
            }
            if WhitelistManager.isWhitelisted(item) {
                skippedNotes.append("白名单路径，跳过：\(item.path.path)")
                return false
            }
            return true
        }

        // 分流：用户域直接进恢复区；系统域先提权暂存
        let normalItems = finalItems.filter { !$0.requiresPrivilege }
        let privilegedItems = finalItems.filter { $0.requiresPrivilege }

        // 1. 用户域批量移入恢复区（按类型分批）
        for kindGroup in [normalItems.filter { !$0.isDirectory }, normalItems.filter { $0.isDirectory }] {
            guard !kindGroup.isEmpty else { continue }
            let kind: RestoreEntryKind = kindGroup[0].isDirectory ? .directory : .file
            do {
                let entries = try await restoreBin.moveIn(
                    items: kindGroup.map { $0.path },
                    kind: kind,
                    sourceNote: "系统垃圾清理"
                )
                movedCount += entries.count
                freedBytes += entries.reduce(Int64(0)) { $0 + $1.sizeBytes }
            } catch {
                errorNotes.append("恢复区移入失败：\(error.localizedDescription)")
            }
        }

        // 2. 系统域：提权 → 暂存区 → 恢复区
        if !privilegedItems.isEmpty {
            do {
                let moved = try await PrivilegedMover.moveWithAdmin(paths: privilegedItems.map { $0.path.path })
                if !moved.isEmpty {
                    let entries = try await restoreBin.moveIn(
                        items: moved.map { URL(fileURLWithPath: $0) },
                        kind: .directory,
                        sourceNote: "系统垃圾清理（管理员授权）"
                    )
                    movedCount += entries.count
                    freedBytes += entries.reduce(Int64(0)) { $0 + $1.sizeBytes }
                }
            } catch {
                skippedNotes.append("管理员授权未完成，\(privilegedItems.count) 个系统域路径未清理：\(error.localizedDescription)")
            }
        }

        let result = CleanExecutionResult(
            attemptedCount: finalItems.count,
            movedCount: movedCount,
            freedBytes: freedBytes,
            skippedNotes: skippedNotes,
            errorNotes: errorNotes
        )
        MacLog.service.infoPub("[系统清理] 清理完成：成功 \(movedCount)/\(finalItems.count)，释放 \(ByteSize.humanReadable(freedBytes))，跳过 \(skippedNotes.count)，错误 \(errorNotes.count)")
        return result
    }
}
