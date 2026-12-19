/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 规则求值器 —— 把规则翻译成具体的候选清理项。
 *               职责：路径展开（~ / 通配）→ 存在性检查 → 条件过滤（年龄/应用未运行/排除项/保护区）→ 产出 CleanItem。
 *               注意：这里产出的是"候选"（size 为 0），目录大小由 ScannerKit 的测量器补齐（异步、可并发）。
 */

import Foundation
import AppKit
import os
import MacCleanCore

/// 规则求值器
public struct RuleEvaluator: Sendable {

    /// 求值全部规则，返回候选清理项（未计大小）
    /// - Parameters:
    ///   - rules: 生效规则
    ///   - onProgress: 每条规则开始求值时回调（中文进度行，UI 滚动显示）
    /// - Returns: 候选项数组（已通过全部过滤条件）
    public static func evaluate(
        rules: [CleanupRule],
        now: Date = Date(),
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async -> [CleanItem] {
        var candidates: [CleanItem] = []
        var seenPaths = Set<String>()

        for rule in rules {
            MacLog.rules.debugPub("[规则引擎] 求值规则：\(rule.id)（\(rule.title)）")
            onProgress?("[规则] 正在检查：\(rule.title)")
            let items = await evaluateRule(rule, now: now)
            for item in items {
                // 边界情况：多条规则命中同一路径 —— 只保留第一条（先到先得，规则顺序即优先级）
                if seenPaths.contains(item.id) {
                    MacLog.rules.debugPub("[规则引擎] 路径已被其他规则命中，跳过：\(item.id)")
                    continue
                }
                seenPaths.insert(item.id)
                candidates.append(item)
            }
        }
        MacLog.rules.infoPub("[规则引擎] 求值完成：\(rules.count) 条规则 → \(candidates.count) 个候选路径")
        return candidates
    }

    /// 求值单条规则
    private static func evaluateRule(_ rule: CleanupRule, now: Date) async -> [CleanItem] {
        // 条件 1：要求未运行的应用如果正在运行，整条规则跳过（避免清理正在使用的缓存）
        for appName in rule.requiredAppsNotRunning {
            if NSWorkspace.shared.runningApplications.contains(where: {
                $0.localizedName == appName || $0.executableURL?.lastPathComponent == appName
            }) {
                MacLog.rules.infoPub("[规则引擎] 规则跳过（应用 \(appName) 正在运行）：\(rule.id)")
                return []
            }
        }

        var items: [CleanItem] = []
        for rawPath in rule.paths {
            let expanded = PathExpander.expand(rawPath)
            let resolved = resolveGlob(expanded)
            for path in resolved {
                if let item = inspect(path: path, rule: rule, now: now) {
                    items.append(item)
                }
            }
        }
        return items
    }

    /// 展开末层通配：~/Library/Caches/* → Caches 下所有子项
    private static func resolveGlob(_ expanded: String) -> [String] {
        guard PathExpander.containsGlob(expanded) else { return [expanded] }

        let parentPath = (expanded as NSString).deletingLastPathComponent
        let pattern = (expanded as NSString).lastPathComponent
        let fm = FileManager.default

        // 边界情况：父目录不存在（应用从未装过/从未运行），安静返回空
        guard fm.fileExists(atPath: parentPath) else { return [] }
        let children = (try? fm.contentsOfDirectory(atPath: parentPath)) ?? []
        return children
            .filter { PathExpander.matchGlob(pattern: pattern, text: $0) }
            .map { parentPath + "/" + $0 }
            .sorted()
    }

    /// 检查单个候选路径：保护区/排除项/年龄/云盘占位，全部通过才产出 CleanItem
    private static func inspect(path rawPath: String, rule: CleanupRule, now: Date) -> CleanItem? {
        let url = URL(fileURLWithPath: rawPath)
        let fm = FileManager.default

        // 防线 1：保护区硬拒绝（规则写错也删不掉系统目录）
        if let reason = ProtectedPaths.protectionReason(for: url) {
            MacLog.rules.errorPub("[规则引擎] 规则 \(rule.id) 命中保护区，拒绝：\(url.path)，原因：\(reason)")
            return nil
        }

        // MacClean 自身数据绝不清理（恢复区在这里，删了等于自毁撤销能力）
        if url.path.hasPrefix(AppDirectories.appSupport.path) {
            MacLog.rules.infoPub("[规则引擎] 跳过 MacClean 自身数据：\(url.path)")
            return nil
        }

        // 防线 2：排除前缀
        let standardized = url.standardizedFileURL.path
        let isExcluded = rule.exclude.contains { raw in
            let expanded = PathExpander.expand(raw)
            return standardized.hasPrefix(expanded)
        }
        if isExcluded {
            MacLog.rules.debugPub("[规则引擎] 命中排除项，跳过：\(standardized)")
            return nil
        }

        // 边界情况：路径不存在（应用未安装等），安静跳过
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return nil }

        // 属性读取（存在性刚验证过，失败也按缺省继续）
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        let modifiedAt = values?.contentModificationDate
        let isICloudItem = values?.isUbiquitousItem ?? false
        let downloadStatus = values?.ubiquitousItemDownloadingStatus

        // 防线 3：iCloud 占位文件（内容没在本机）—— 报告大小没意义且不能删
        if isICloudItem, downloadStatus != nil, downloadStatus != .current {
            MacLog.rules.infoPub("[规则引擎] iCloud 占位文件跳过：\(url.path)")
            return nil
        }

        // 条件 2：文件年龄（minAgeDays > 0 时，只收比阈值更旧的）
        if rule.minAgeDays > 0, let modified = modifiedAt {
            let cutoff = now.addingTimeInterval(-Double(rule.minAgeDays) * 86400)
            if modified > cutoff {
                MacLog.rules.debugPub("[规则引擎] 文件太新跳过（阈值 \(rule.minAgeDays) 天）：\(url.path)")
                return nil
            }
        }

        let isDir = isDirectory.boolValue
        let size: Int64 = isDir ? 0 : Int64(values?.fileSize ?? 0)

        // 条件 3：单文件大小上限（防误删超大文件被误判为缓存；目录不限制）
        if let maxSize = rule.maxSizeBytes, !isDir, size > maxSize {
            MacLog.rules.infoPub("[规则引擎] 文件超过大小上限跳过（\(ByteSize.humanReadable(size)) > \(ByteSize.humanReadable(maxSize))）：\(url.path)")
            return nil
        }

        return CleanItem(
            path: url,
            displayName: url.lastPathComponent,
            sizeBytes: size,
            isDirectory: isDir,
            safety: rule.safety,
            source: .systemRule,
            groupID: rule.category.rawValue,
            ruleID: rule.id,
            note: rule.note.isEmpty ? nil : rule.note,
            modifiedAt: modifiedAt,
            requiresPrivilege: ProtectedPaths.requiresPrivilege(for: url),
            isICloudPlaceholder: false
        )
    }
}
