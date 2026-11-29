/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: AI 缓存清理编排服务 —— 扫描（转发 AgentScanner）+ 清理（targets 全部入恢复区）。
 *               清理前二次校验：白名单、保护区、应用占用。
 */

import Foundation
import MacCleanCore
import RestoreKit
import AgentRegistryKit
import os

/// AI 缓存清理服务
public final class AICacheService: @unchecked Sendable {

    /// 受管废纸篓
    private let restoreBin: RestoreBin

    public init(restoreBin: RestoreBin) {
        self.restoreBin = restoreBin
    }

    /// 扫描全部 AI 工具目录
    /// - Parameter onProgress: 进度回调（中文行：当前工具与路径）
    public func scan(onProgress: (@Sendable (String) -> Void)? = nil) async -> [AgentScanResult] {
        await AgentScanner.scan(onProgress: onProgress)
    }

    /// 执行清理：勾选规则的实际 targets 全部移入恢复区
    /// - Parameter results: 用户勾选的扫描结果
    public func clean(results: [AgentScanResult]) async -> CleanExecutionResult {
        MacLog.service.infoPub("[AI 清理] 开始清理 \(results.count) 条规则")
        var skippedNotes: [String] = []
        var errorNotes: [String] = []
        var movedCount = 0
        var freedBytes: Int64 = 0

        for result in results {
            // 二次校验：占用中的应用
            if !result.blockedByRunning.isEmpty {
                skippedNotes.append("\(result.toolName)（\(result.displayPath)）被占用：\(result.blockedByRunning.joined(separator: ", ")) 运行中")
                continue
            }
            // 二次校验：白名单
            let whitelistHit = result.targets.contains { target in
                WhitelistManager.allPaths().contains { path in
                    target.path.hasPrefix(path)
                }
            }
            if whitelistHit {
                skippedNotes.append("白名单路径，跳过：\(result.displayPath)")
                continue
            }

            // 分文件/目录批次移入恢复区
            let files = result.targets.filter { !AgentScanner.isDirectory($0) }
            let dirs = result.targets.filter { AgentScanner.isDirectory($0) }
            do {
                if !files.isEmpty {
                    let entries = try await restoreBin.moveIn(items: files, kind: .file, sourceNote: "AI 缓存清理：\(result.toolName)")
                    movedCount += entries.count
                    freedBytes += entries.reduce(Int64(0)) { $0 + $1.sizeBytes }
                }
                if !dirs.isEmpty {
                    let entries = try await restoreBin.moveIn(items: dirs, kind: .directory, sourceNote: "AI 缓存清理：\(result.toolName)")
                    movedCount += entries.count
                    freedBytes += entries.reduce(Int64(0)) { $0 + $1.sizeBytes }
                }
                MacLog.service.infoPub("[AI 清理] 规则完成：\(result.id)（\(ByteSize.humanReadable(result.sizeBytes))）")
            } catch {
                errorNotes.append("\(result.toolName) 清理失败：\(error.localizedDescription)")
            }
        }

        let output = CleanExecutionResult(
            attemptedCount: results.count,
            movedCount: movedCount,
            freedBytes: freedBytes,
            skippedNotes: skippedNotes,
            errorNotes: errorNotes
        )
        MacLog.service.infoPub("[AI 清理] 完成：释放 \(ByteSize.humanReadable(freedBytes))")
        return output
    }
}
