/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: AI 工具目录扫描器 —— 把注册表规则翻译成可清理目标。
 *               五种模式的语义：
 *               - wholePath：整路径作为目标；
 *               - ageFiltered：递归收集超过 N 天的文件逐个作为目标（保留目录结构与近期文件）；
 *               - electronCaches：仅指定缓存子目录存在时作为目标；
 *               - oldVersionsKeepCurrent：解析符号链接保留当前版本，其余版本目录为目标；
 *               - modelWeights：权重目录下的文件作为目标。
 *               输出 AgentScanResult：UI 直接展示，清理服务直接执行。
 */

import Foundation
import AppKit
import MacCleanCore
import ScannerKit
import os

/// 单条规则扫描结果
public struct AgentScanResult: Identifiable, Hashable, Sendable {
    /// 规则 id
    public let id: String
    /// 所属工具信息
    public let toolID: String
    public let toolName: String
    public let toolSymbol: String
    public let categoryName: String
    /// 展示路径
    public let displayPath: String
    /// 安全等级
    public let safety: SafetyLevel
    /// 中文说明
    public let note: String
    /// 总大小
    public let sizeBytes: Int64
    /// 目标条数
    public let fileCount: Int
    /// 实际清理目标
    public let targets: [URL]
    /// 占用中的应用（非空时禁止清理）
    public let blockedByRunning: [String]
}

/// AI 工具目录扫描器
public enum AgentScanner {

    /// 扫描全部注册表规则（不存在的路径安静跳过）
    /// - Parameter onProgress: 每条规则开始扫描时回调（中文进度行，UI 滚动显示）
    public static func scan(onProgress: (@Sendable (String) -> Void)? = nil) async -> [AgentScanResult] {
        let startTime = Date()
        var results: [AgentScanResult] = []
        let fm = FileManager.default

        MacLog.agent.infoPub("[AI 扫描] 开始扫描 \(AgentRegistry.tools.count) 个工具的目录规则")

        for tool in AgentRegistry.tools {
            for rule in tool.rules {
                onProgress?("[AI] \(tool.name) · \(rule.path)")
                let expanded = PathExpander.expand(rule.path)

                // 应用占用检测（业务硬约束 3）
                let blocked = rule.appsMustNotRun.filter { appName in
                    NSWorkspace.shared.runningApplications.contains {
                        $0.localizedName == appName || $0.executableURL?.lastPathComponent == appName
                    }
                }

                guard fm.fileExists(atPath: expanded) else {
                    MacLog.agent.debugPub("[AI 扫描] 路径不存在，跳过规则：\(rule.id)")
                    continue
                }

                // 按模式解析目标
                let resolved = resolveTargets(rule: rule, basePath: expanded)
                guard !resolved.targets.isEmpty else {
                    MacLog.agent.debugPub("[AI 扫描] 无可清理目标：\(rule.id)")
                    continue
                }

                // 汇总大小（目录测量 + 文件属性）
                let dirTargets = resolved.targets.filter { isDirectory($0) }
                let dirSizes = await DirectorySizer.measureAll(dirTargets, maxConcurrency: 8)
                var totalBytes: Int64 = 0
                for target in resolved.targets {
                    if isDirectory(target) {
                        totalBytes += dirSizes[target] ?? 0
                    } else {
                        let values = try? target.resourceValues(forKeys: [.fileSizeKey])
                        totalBytes += Int64(values?.fileSize ?? 0)
                    }
                }

                let result = AgentScanResult(
                    id: rule.id,
                    toolID: tool.id,
                    toolName: tool.name,
                    toolSymbol: tool.symbol,
                    categoryName: tool.category.rawValue,
                    displayPath: rule.path,
                    safety: rule.safety,
                    note: rule.note,
                    sizeBytes: totalBytes,
                    fileCount: resolved.targets.count,
                    targets: resolved.targets,
                    blockedByRunning: blocked
                )
                results.append(result)
                MacLog.agent.debugPub("[AI 扫描] \(rule.id)：\(resolved.targets.count) 个目标，\(ByteSize.humanReadable(totalBytes))")
            }
        }

        let total = results.reduce(Int64(0)) { $0 + $1.sizeBytes }
        MacLog.agent.infoPub("[AI 扫描] 完成：\(results.count) 条规则命中，合计 \(ByteSize.humanReadable(total))，耗时 \(String(format: "%.2f", Date().timeIntervalSince(startTime))) 秒")
        return results.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    /// 按模式解析清理目标
    static func resolveTargets(rule: AgentPathRule, basePath: String) -> (targets: [URL], reason: String) {
        let fm = FileManager.default
        let baseURL = URL(fileURLWithPath: basePath)

        switch rule.mode {
        case .wholePath:
            return ([baseURL], "整路径")

        case .ageFiltered(let minDays):
            // 递归收集超龄文件（逐文件为目标，保留近期文件不动）
            let cutoff = Date().addingTimeInterval(-Double(minDays) * 86400)
            var files: [URL] = []
            let enumerator = fm.enumerator(at: baseURL, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey])
            while let element = enumerator?.nextObject() as? URL {
                let values = try? element.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
                guard values?.isRegularFile == true else { continue }
                if let modified = values?.contentModificationDate, modified < cutoff {
                    files.append(element)
                }
            }
            return (files, "超过 \(minDays) 天的文件")

        case .electronCaches(let subdirs):
            // 只收集实际存在的缓存子目录
            let existing = subdirs
                .map { baseURL.appendingPathComponent($0, isDirectory: true) }
                .filter { fm.fileExists(atPath: $0.path) }
            return (existing, "Electron 缓存子目录")

        case .oldVersionsKeepCurrent:
            // 找出当前版本符号链接指向的真实路径
            var keepPaths = Set<String>()
            let symlinkCandidates = [
                NSHomeDirectory() + "/.local/bin/claude",
                NSHomeDirectory() + "/.local/bin/codex"
            ]
            for candidate in symlinkCandidates {
                if let destination = try? fm.destinationOfSymbolicLink(atPath: candidate) {
                    // 链接目标是相对路径（../share/claude/versions/xxx）时做标准化
                    let resolvedURL = URL(fileURLWithPath: destination).standardizedFileURL
                    // 向上找到 versions 目录的子项作为保留对象
                    var component = resolvedURL.path
                    if component.contains("/versions/") {
                        let afterVersions = component.components(separatedBy: "/versions/").dropFirst().joined(separator: "/versions/")
                        let versionName = afterVersions.components(separatedBy: "/").first ?? ""
                        let versionsRoot = component.components(separatedBy: "/versions/").first! + "/versions/" + versionName
                        component = versionsRoot
                    }
                    keepPaths.insert(component)
                }
            }
            // 全部版本目录，排除当前版本
            let children = (try? fm.contentsOfDirectory(atPath: basePath)) ?? []
            let targets = children
                .map { baseURL.appendingPathComponent($0) }
                .filter { !keepPaths.contains($0.standardizedFileURL.path) }
                .filter { isDirectory($0) }
            if !keepPaths.isEmpty {
                MacLog.agent.debugPub("[AI 扫描] 保留当前版本：\(keepPaths.joined(separator: ", "))")
            }
            return (targets, "保留当前版本外全部清理")

        case .modelWeights:
            // 权重目录下的文件（blobs/快照等）逐文件为目标
            var files: [URL] = []
            let enumerator = fm.enumerator(at: baseURL, includingPropertiesForKeys: [.isRegularFileKey])
            while let element = enumerator?.nextObject() as? URL {
                let values = try? element.resourceValues(forKeys: [.isRegularFileKey])
                if values?.isRegularFile == true {
                    files.append(element)
                }
            }
            return (files, "模型权重文件")
        }
    }

    /// 判断是否目录
    public static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return isDirectory.boolValue
    }
}
