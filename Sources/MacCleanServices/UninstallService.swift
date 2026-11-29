/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 应用卸载编排服务 —— 完整卸载流程：
 *               1. 校验（系统应用拒绝、运行检测优雅退出）；
 *               2. Preferences plist 复制备份入恢复区（copyIn，原文件不动）；
 *               3. 应用本体 + 勾选残留移入恢复区（系统域走管理员提权暂存）。
 *               所有内容 30 天可还原。
 */

import Foundation
import AppKit
import MacCleanCore
import RestoreKit
import UninstallKit
import os

/// 应用卸载服务
public final class UninstallService: @unchecked Sendable {

    /// 受管废纸篓
    private let restoreBin: RestoreBin

    public init(restoreBin: RestoreBin) {
        self.restoreBin = restoreBin
    }

    /// 扫描应用残留（转发 UninstallKit，保持 Services 统一入口）
    public func scanLeftovers(for app: InstalledApp) async -> [CleanItem] {
        await LeftoverScanner.scanLeftovers(for: app)
    }

    /// 执行卸载 / 残留清理
    /// - Parameters:
    ///   - app: 目标应用
    ///   - leftovers: 用户勾选的残留项
    ///   - includeBundle: 是否卸载应用本体（false = 仅清理残留，应用保留）
    /// - Returns: 清理结果
    public func uninstall(app: InstalledApp, leftovers: [CleanItem], includeBundle: Bool = true) async -> CleanExecutionResult {
        let bundleNote = includeBundle ? "卸载" : "保留"
        MacLog.uninstall.infoPub("[卸载] 开始：\(app.displayName)（本体：\(bundleNote)），勾选残留 \(leftovers.count) 项")

        var skippedNotes: [String] = []
        var errorNotes: [String] = []
        var movedCount = 0
        var freedBytes: Int64 = 0

        // 防线 1：系统应用拒绝卸载
        guard !app.isSystem else {
            MacLog.uninstall.errorPub("[卸载] 拒绝卸载系统应用：\(app.displayName)")
            return CleanExecutionResult(attemptedCount: 0, movedCount: 0, freedBytes: 0, skippedNotes: ["系统应用不可卸载：\(app.displayName)"], errorNotes: [])
        }

        // 防线 2：应用本体与目标残留保护区校验
        if let reason = ProtectedPaths.protectionReason(for: app.path) {
            return CleanExecutionResult(attemptedCount: 0, movedCount: 0, freedBytes: 0, skippedNotes: ["目标受保护：\(reason)"], errorNotes: [])
        }

        // 步骤 1：运行检测 —— 优雅退出
        if let running = findRunningApp(bundleID: app.bundleID) {
            MacLog.uninstall.infoPub("[卸载] 应用正在运行，请求退出：\(app.displayName)")
            let terminated = await requestTerminate(running)
            if !terminated {
                skippedNotes.append("应用未响应退出请求，已跳过本体删除（残留未动）：\(app.displayName)")
                return CleanExecutionResult(attemptedCount: 0, movedCount: 0, freedBytes: 0, skippedNotes: skippedNotes, errorNotes: [])
            }
        }

        // 步骤 2：Preferences plist 复制备份（原文件不动，随残留清理一起被移走）
        let prefPlists = leftovers.filter {
            $0.path.path.contains("/Preferences/") && $0.path.pathExtension == "plist"
        }
        if !prefPlists.isEmpty {
            do {
                let backups = try await restoreBin.copyIn(
                    items: prefPlists.map { $0.path },
                    kind: .plistBackup,
                    sourceNote: "卸载 \(app.displayName) 前的配置备份"
                )
                MacLog.uninstall.infoPub("[卸载] 配置备份完成：\(backups.count) 份")
            } catch {
                // 备份失败不阻塞卸载（用户已确认），但要记录
                errorNotes.append("配置备份失败（继续卸载）：\(error.localizedDescription)")
            }
        }

        // 步骤 3：应用本体入恢复区（includeBundle=false 时跳过，仅清理残留）
        if includeBundle {
            do {
                let entries = try await restoreBin.moveIn(
                    items: [app.path],
                    kind: .appBundle,
                    sourceNote: "卸载应用：\(app.displayName)"
                )
                movedCount += entries.count
                freedBytes += entries.reduce(Int64(0)) { $0 + $1.sizeBytes }
            } catch {
                errorNotes.append("应用本体移入恢复区失败：\(error.localizedDescription)")
            }
        } else {
            skippedNotes.append("应用本体保留（仅清理残留）")
        }

        // 步骤 4：残留分流清理（用户域直入 / 系统域提权）
        let normalLeftovers = leftovers.filter { !$0.requiresPrivilege }
        let privilegedLeftovers = leftovers.filter { $0.requiresPrivilege }

        for kindGroup in [normalLeftovers.filter { !$0.isDirectory }, normalLeftovers.filter { $0.isDirectory }] {
            guard !kindGroup.isEmpty else { continue }
            let kind: RestoreEntryKind = kindGroup[0].isDirectory ? .directory : .file
            do {
                let entries = try await restoreBin.moveIn(
                    items: kindGroup.map { $0.path },
                    kind: kind,
                    sourceNote: "卸载 \(app.displayName) 残留"
                )
                movedCount += entries.count
                freedBytes += entries.reduce(Int64(0)) { $0 + $1.sizeBytes }
            } catch {
                errorNotes.append("残留移入失败：\(error.localizedDescription)")
            }
        }

        if !privilegedLeftovers.isEmpty {
            do {
                let moved = try await PrivilegedMover.moveWithAdmin(paths: privilegedLeftovers.map { $0.path.path })
                if !moved.isEmpty {
                    let entries = try await restoreBin.moveIn(
                        items: moved.map { URL(fileURLWithPath: $0) },
                        kind: .directory,
                        sourceNote: "卸载 \(app.displayName) 系统域残留"
                    )
                    movedCount += entries.count
                    freedBytes += entries.reduce(Int64(0)) { $0 + $1.sizeBytes }
                }
            } catch {
                skippedNotes.append("管理员授权未完成，\(privilegedLeftovers.count) 个系统域残留未清理：\(error.localizedDescription)")
            }
        }

        let result = CleanExecutionResult(
            attemptedCount: leftovers.count + (includeBundle ? 1 : 0),
            movedCount: movedCount,
            freedBytes: freedBytes,
            skippedNotes: skippedNotes,
            errorNotes: errorNotes
        )
        MacLog.uninstall.infoPub("[卸载] 完成：\(app.displayName)，成功移入 \(movedCount) 项，释放 \(ByteSize.humanReadable(freedBytes))")
        return result
    }

    /// 查找正在运行的目标应用
    private func findRunningApp(bundleID: String) -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == bundleID }
    }

    /// 请求应用退出并等待（最多 8 秒）
    /// - Returns: 是否已成功退出
    private func requestTerminate(_ running: NSRunningApplication) async -> Bool {
        running.terminate()
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            if running.isTerminated { return true }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        // 边界情况：普通退出超时，尝试强杀（记录日志，失败则跳过删除）
        MacLog.uninstall.infoPub("[卸载] 优雅退出超时，尝试强制退出")
        running.forceTerminate()
        for _ in 0..<10 {
            if running.isTerminated { return true }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return running.isTerminated
    }
}
