/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 卸载残留扫描器 —— 给定应用身份，在 20 个标准位置找出关联残留。
 *               匹配策略（参考 Pearcleaner 思路）：
 *               1. bundleID 精确包含 —— Containers / Group Containers / Saved Application State；
 *               2. 名称 token 宽松包含 —— Application Support / Caches / WebKit 等；
 *               3. Preferences 特殊约束 —— 只认 bundleID.plist 形态或含 token 的 .plist，避免误删他人配置。
 *               注意：只枚举一级目录保证速度；结果全部 review/safe 级，用户勾选确认后才删。
 */

import Foundation
import MacCleanCore
import ScannerKit
import os

/// 残留扫描器
public enum LeftoverScanner {

    /// 搜索根定义
    struct SearchRoot {
        /// 相对路径（支持 ~ 展开）
        let relativePath: String
        /// 匹配模式
        let matchMode: MatchMode
        /// 残留项安全等级
        let safety: SafetyLevel
        /// 中文说明（用户可见）
        let note: String
        /// 是否系统域（需要管理员权限）
        let isSystemDomain: Bool
    }

    /// 匹配模式
    enum MatchMode {
        case loose             // 文件名包含任意身份 token
        case bundleIDOnly      // 文件名必须包含 bundleID（严格）
        case preferencesPlist  // plist 后缀约束
    }

    /// 全部搜索根（用户域 + 系统域）
    static let searchRoots: [SearchRoot] = [
        // 用户域
        SearchRoot(relativePath: "~/Library/Application Support", matchMode: .loose, safety: .review, note: "应用数据（可能包含用户文档，请确认）", isSystemDomain: false),
        SearchRoot(relativePath: "~/Library/Caches", matchMode: .loose, safety: .safe, note: "应用缓存", isSystemDomain: false),
        SearchRoot(relativePath: "~/Library/Preferences", matchMode: .preferencesPlist, safety: .review, note: "偏好设置（删除前自动备份）", isSystemDomain: false),
        SearchRoot(relativePath: "~/Library/Logs", matchMode: .loose, safety: .safe, note: "应用日志", isSystemDomain: false),
        SearchRoot(relativePath: "~/Library/Saved Application State", matchMode: .bundleIDOnly, safety: .safe, note: "窗口状态", isSystemDomain: false),
        SearchRoot(relativePath: "~/Library/HTTPStorages", matchMode: .loose, safety: .safe, note: "HTTP 存储", isSystemDomain: false),
        SearchRoot(relativePath: "~/Library/WebKit", matchMode: .loose, safety: .safe, note: "WebKit 数据", isSystemDomain: false),
        SearchRoot(relativePath: "~/Library/Cookies", matchMode: .loose, safety: .safe, note: "Cookies（二进制）", isSystemDomain: false),
        SearchRoot(relativePath: "~/Library/Containers", matchMode: .bundleIDOnly, safety: .review, note: "沙盒容器数据", isSystemDomain: false),
        SearchRoot(relativePath: "~/Library/Group Containers", matchMode: .bundleIDOnly, safety: .review, note: "共享沙盒容器", isSystemDomain: false),
        SearchRoot(relativePath: "~/Library/Application Scripts", matchMode: .loose, safety: .review, note: "应用脚本", isSystemDomain: false),
        SearchRoot(relativePath: "~/Library/LaunchAgents", matchMode: .loose, safety: .review, note: "用户启动项", isSystemDomain: false),
        // 系统域（需管理员权限）
        SearchRoot(relativePath: "/Library/Application Support", matchMode: .loose, safety: .review, note: "系统域应用数据", isSystemDomain: true),
        SearchRoot(relativePath: "/Library/Caches", matchMode: .loose, safety: .safe, note: "系统域缓存", isSystemDomain: true),
        SearchRoot(relativePath: "/Library/Preferences", matchMode: .preferencesPlist, safety: .review, note: "系统域偏好设置", isSystemDomain: true),
        SearchRoot(relativePath: "/Library/LaunchAgents", matchMode: .loose, safety: .review, note: "全局启动项（代理）", isSystemDomain: true),
        SearchRoot(relativePath: "/Library/LaunchDaemons", matchMode: .loose, safety: .review, note: "全局守护进程", isSystemDomain: true),
        SearchRoot(relativePath: "/Library/PrivilegedHelperTools", matchMode: .loose, safety: .review, note: "特权助手工具", isSystemDomain: true),
        SearchRoot(relativePath: "/Library/PreferencePanes", matchMode: .loose, safety: .review, note: "系统偏好面板", isSystemDomain: true),
        SearchRoot(relativePath: "/Library/Internet Plug-Ins", matchMode: .loose, safety: .review, note: "网络插件", isSystemDomain: true)
    ]

    /// 扫描指定应用的残留（不含应用本体）
    /// - Returns: 残留清理项（按大小降序），目录大小已并发测量
    public static func scanLeftovers(for app: InstalledApp) async -> [CleanItem] {
        let startTime = Date()
        let fm = FileManager.default
        let tokens = app.matchTokens
        var candidates: [CleanItem] = []
        var seenPaths = Set<String>()

        MacLog.uninstall.infoPub("[残留扫描] 开始：\(app.displayName)（bundleID: \(app.bundleID)，token 数 \(tokens.count)）")

        for root in searchRoots {
            let rootURL = URL(fileURLWithPath: PathExpander.expand(root.relativePath), isDirectory: true)
            guard fm.fileExists(atPath: rootURL.path) else { continue }

            // 一级枚举：性能可预期
            let children = (try? fm.contentsOfDirectory(atPath: rootURL.path)) ?? []
            for child in children {
                let childURL = rootURL.appendingPathComponent(child)

                // MacClean 自身数据绝不匹配（避免自删）
                if childURL.path.hasPrefix(AppDirectories.appSupport.path) { continue }

                guard matchesIdentity(child, root: root, app: app, tokens: tokens) else { continue }

                // 边界情况：跨根重复命中只收一次
                let key = childURL.standardizedFileURL.path
                guard !seenPaths.contains(key) else { continue }
                seenPaths.insert(key)

                let values = try? childURL.resourceValues(forKeys: [.isDirectoryKey])
                let isDirectory = values?.isDirectory ?? false

                candidates.append(CleanItem(
                    path: childURL,
                    displayName: child,
                    sizeBytes: 0,
                    isDirectory: isDirectory,
                    safety: root.safety,
                    source: .appLeftover,
                    groupID: root.relativePath,
                    note: root.note,
                    requiresPrivilege: root.isSystemDomain
                ))
            }
        }

        // 并发测量目录大小（文件已是准确大小 0 会被覆盖吗？—— 只覆盖目录）
        let dirs = candidates.filter { $0.isDirectory }.map { $0.path }
        let sizes = await DirectorySizer.measureAll(dirs, maxConcurrency: 8)
        var finalItems: [CleanItem] = []
        for item in candidates {
            if item.isDirectory {
                let size = sizes[item.path] ?? 0
                finalItems.append(CleanItem(
                    path: item.path, displayName: item.displayName, sizeBytes: size,
                    isDirectory: true, safety: item.safety, source: item.source,
                    groupID: item.groupID, note: item.note, requiresPrivilege: item.requiresPrivilege
                ))
            } else {
                finalItems.append(item)
            }
        }
        finalItems.sort { $0.sizeBytes > $1.sizeBytes }

        let totalBytes = finalItems.reduce(Int64(0)) { $0 + $1.sizeBytes }
        MacLog.uninstall.infoPub("[残留扫描] 完成：\(app.displayName) → \(finalItems.count) 个残留，\(ByteSize.humanReadable(totalBytes))，耗时 \(String(format: "%.2f", Date().timeIntervalSince(startTime))) 秒")
        return finalItems
    }

    /// 单个候选项是否与应用身份匹配（供单元测试验证匹配策略）
    static func matchesIdentity(_ filename: String, root: SearchRoot, app: InstalledApp, tokens: [String]) -> Bool {
        let nameLower = filename.lowercased()
        let bundleLower = app.bundleID.lowercased()

        switch root.matchMode {
        case .loose:
            // 宽松：文件名包含任意 token（token 已含去空格变体）
            return tokens.contains { nameLower.contains($0) }
        case .bundleIDOnly:
            // 严格：必须包含完整 bundleID
            return nameLower.contains(bundleLower)
        case .preferencesPlist:
            // plist 约束：完整 bundleID.plist 优先；其余必须是 .plist 后缀且含 token
            if nameLower == bundleLower + ".plist" { return true }
            guard filename.lowercased().hasSuffix(".plist") else { return false }
            return tokens.contains { nameLower.contains($0) }
        }
    }
}
