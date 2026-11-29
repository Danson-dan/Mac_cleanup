/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 应用发现器 —— 枚举本机安装的应用。
 *               扫描根：/Applications、/System/Applications、~/Applications。
 *               枚举时不进入 .app 内部（skipDescendants），读 Info.plist 提取身份信息。
 *               边界处理：Info.plist 缺失/损坏的应用跳过并记录日志。
 */

import Foundation
import MacCleanCore
import os

/// 应用发现器
public enum AppDiscoverer {

    /// 扫描的应用目录
    private static let appRoots: [(url: URL, isSystem: Bool)] = [
        (URL(fileURLWithPath: "/Applications"), false),
        (URL(fileURLWithPath: "/System/Applications"), true),
        (URL(fileURLWithPath: NSHomeDirectory() + "/Applications"), false)
    ]

    /// 发现全部已安装应用（按显示名排序）
    public static func discoverInstalledApps() -> [InstalledApp] {
        let startTime = Date()
        let fm = FileManager.default
        var apps: [InstalledApp] = []
        var seenPaths = Set<String>()

        for root in appRoots {
            guard fm.fileExists(atPath: root.url.path) else {
                MacLog.uninstall.debugPub("[应用发现] 目录不存在，跳过：\(root.url.path)")
                continue
            }
            let enumerator = fm.enumerator(
                at: root.url,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: []
            ) { url, error in
                MacLog.uninstall.debugPub("[应用发现] 目录读取失败，跳过：\(url.path)，错误：\(error.localizedDescription)")
                return true
            }

            while let element = enumerator?.nextObject() as? URL {
                // 只认 .app 目录；进入 .app 内部后停止下探
                guard element.pathExtension == "app" else { continue }
                enumerator?.skipDescendants()

                // 边界情况：重复路径（软链等）只收一次
                let standardizedPath = element.standardizedFileURL.path
                guard !seenPaths.contains(standardizedPath) else { continue }
                seenPaths.insert(standardizedPath)

                if let app = readAppIdentity(at: element, isSystem: root.isSystem) {
                    apps.append(app)
                }
            }
        }

        let sorted = apps.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        MacLog.uninstall.infoPub("[应用发现] 发现 \(sorted.count) 个应用（系统应用 \(sorted.filter { $0.isSystem }.count) 个），耗时 \(String(format: "%.2f", Date().timeIntervalSince(startTime))) 秒")
        return sorted
    }

    /// 读取单个应用的 Info.plist 身份信息
    private static func readAppIdentity(at url: URL, isSystem: Bool) -> InstalledApp? {
        let bundle = Bundle(url: url)
        guard let info = bundle?.infoDictionary else {
            MacLog.uninstall.debugPub("[应用发现] Info.plist 缺失，跳过：\(url.path)")
            return nil
        }

        // 边界情况：字段缺失时用文件名兜底
        let bundleID = (info["CFBundleIdentifier"] as? String) ?? url.deletingPathExtension().lastPathComponent
        let executableName = (info["CFBundleExecutable"] as? String) ?? url.deletingPathExtension().lastPathComponent
        let displayName = (info["CFBundleDisplayName"] as? String)
            ?? (info["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent

        return InstalledApp(
            path: url,
            bundleID: bundleID,
            displayName: displayName,
            executableName: executableName,
            isSystem: isSystem
        )
    }
}
