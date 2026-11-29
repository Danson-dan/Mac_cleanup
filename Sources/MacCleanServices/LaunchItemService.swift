/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 启动项管理服务 —— 扫描用户域与系统域的 LaunchAgents/LaunchDaemons plist。
 *               移除 = 移入受管废纸篓（系统域先经管理员提权暂存），30 天可还原。
 *               注意：只做"移除"不做"禁用"（避免改写系统 plist 结构）；MacClean 自身的启动项自动排除。
 */

import Foundation
import MacCleanCore
import RestoreKit
import os

/// 单条启动项
public struct LaunchItem: Identifiable, Hashable, Sendable {
    public var id: String { path.standardizedFileURL.path }
    /// plist 路径
    public let path: URL
    /// 是否系统域（/Library 下，需管理员权限）
    public let isSystemDomain: Bool
    /// 展示名（去扩展名）
    public var displayName: String { path.deletingPathExtension().lastPathComponent }

    public init(path: URL, isSystemDomain: Bool) {
        self.path = path
        self.isSystemDomain = isSystemDomain
    }
}

/// 启动项服务
public final class LaunchItemService: @unchecked Sendable {

    public init() {}

    /// 扫描全部启动项（用户域 + 系统域；目录不存在安静跳过）
    public func scan() -> [LaunchItem] {
        let fm = FileManager.default
        var items: [LaunchItem] = []
        var seen = Set<String>()

        let roots: [(String, Bool)] = [
            ("~/Library/LaunchAgents", false),
            ("/Library/LaunchAgents", true),
            ("/Library/LaunchDaemons", true)
        ]

        for (raw, isSystem) in roots {
            let url = URL(fileURLWithPath: PathExpander.expand(raw), isDirectory: true)
            guard fm.fileExists(atPath: url.path) else { continue }
            let children = (try? fm.contentsOfDirectory(atPath: url.path)) ?? []
            for child in children where child.hasSuffix(".plist") {
                let full = url.appendingPathComponent(child)
                // MacClean 自身排除
                if full.path.hasPrefix(AppDirectories.appSupport.path) { continue }
                // 保护区兜底
                if ProtectedPaths.protectionReason(for: full) != nil { continue }
                let key = full.standardizedFileURL.path
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                items.append(LaunchItem(path: full, isSystemDomain: isSystem))
            }
        }

        let sorted = items.sorted { $0.isSystemDomain == $1.isSystemDomain ? $0.displayName < $1.displayName : !$0.isSystemDomain }
        MacLog.service.infoPub("[启动项] 扫描完成：\(sorted.count) 项（系统域 \(sorted.filter { $0.isSystemDomain }.count)）")
        return sorted
    }

    /// 移除选中启动项（入恢复区；系统域走提权暂存）
    public func remove(items: [LaunchItem], restoreBin: RestoreBin) async -> CleanExecutionResult {
        MacLog.service.infoPub("[启动项] 开始移除 \(items.count) 项")
        var skippedNotes: [String] = []
        var errorNotes: [String] = []
        var movedCount = 0
        var freedBytes: Int64 = 0

        let normal = items.filter { !$0.isSystemDomain }
        let privileged = items.filter { $0.isSystemDomain }

        if !normal.isEmpty {
            do {
                let entries = try await restoreBin.moveIn(items: normal.map { $0.path }, kind: .file, sourceNote: "启动项移除")
                movedCount += entries.count
                freedBytes += entries.reduce(Int64(0)) { $0 + $1.sizeBytes }
            } catch {
                errorNotes.append("用户域启动项移除失败：\(error.localizedDescription)")
            }
        }

        if !privileged.isEmpty {
            do {
                let moved = try await PrivilegedMover.moveWithAdmin(paths: privileged.map { $0.path.path })
                if !moved.isEmpty {
                    let entries = try await restoreBin.moveIn(items: moved.map { URL(fileURLWithPath: $0) }, kind: .file, sourceNote: "启动项移除（管理员授权）")
                    movedCount += entries.count
                    freedBytes += entries.reduce(Int64(0)) { $0 + $1.sizeBytes }
                }
            } catch {
                skippedNotes.append("管理员授权未完成，\(privileged.count) 项系统域启动项未移除")
            }
        }

        return CleanExecutionResult(attemptedCount: items.count, movedCount: movedCount, freedBytes: freedBytes, skippedNotes: skippedNotes, errorNotes: errorNotes)
    }
}
