/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 启动项管理服务（参考设计稿升级版）——
 *               解析 LaunchAgents/LaunchDaemons 的 plist（Label / Disabled / RunAtLoad），
 *               按"应用"聚合分组（状态 = 全部开启 / 部分开启 / 全部关闭）；
 *               支持组级启用开关（写 plist Disabled 字段，系统域走管理员提权）与单项移除（入恢复区）。
 *               注意：开关状态在 launchd 重载（重启/重新登录）后生效，UI 需明示。
 */

import Foundation
import MacCleanCore
import RestoreKit
import os

/// 启动项域
public enum LaunchDomain: String, Sendable {
    case user = "用户域"
    case agents = "系统 LaunchAgents"
    case daemons = "系统 LaunchDaemons"
}

/// 单条启动项（一个 plist）
public struct LaunchItemEntry: Identifiable, Hashable, Sendable {
    public var id: String { path.standardizedFileURL.path }
    public let path: URL
    public let domain: LaunchDomain
    /// plist 的 Label（通常为 bundle id 形式）
    public let label: String
    /// 推断的应用名
    public let appName: String
    /// 当前是否启用（Disabled != true）
    public let isEnabled: Bool

    public init(path: URL, domain: LaunchDomain, label: String, appName: String, isEnabled: Bool) {
        self.path = path
        self.domain = domain
        self.label = label
        self.appName = appName
        self.isEnabled = isEnabled
    }
}

/// 组状态
public enum LaunchGroupStatus: String, Sendable {
    case allOn = "全部开启"
    case partial = "部分开启"
    case allOff = "全部关闭"
}

/// 按应用聚合的启动项组
public struct LaunchAppGroup: Identifiable, Sendable {
    public var id: String { appName }
    public let appName: String
    public let entries: [LaunchItemEntry]
    /// 组状态徽章
    public var status: LaunchGroupStatus {
        let onCount = entries.filter { $0.isEnabled }.count
        if onCount == entries.count { return .allOn }
        if onCount == 0 { return .allOff }
        return .partial
    }

    public init(appName: String, entries: [LaunchItemEntry]) {
        self.appName = appName
        self.entries = entries
    }
}

/// 启动项服务
public final class LaunchItemService: @unchecked Sendable {

    public init() {}

    /// 扫描并按应用聚合（plist 解析失败的单项跳过并记日志）
    public func scanGroups() -> [LaunchAppGroup] {
        let startTime = Date()
        let fm = FileManager.default
        var entries: [LaunchItemEntry] = []
        var seen = Set<String>()

        let roots: [(String, LaunchDomain)] = [
            ("~/Library/LaunchAgents", .user),
            ("/Library/LaunchAgents", .agents),
            ("/Library/LaunchDaemons", .daemons)
        ]

        for (raw, domain) in roots {
            let url = URL(fileURLWithPath: PathExpander.expand(raw), isDirectory: true)
            guard fm.fileExists(atPath: url.path) else { continue }
            let children = (try? fm.contentsOfDirectory(atPath: url.path)) ?? []
            for child in children where child.hasSuffix(".plist") {
                let full = url.appendingPathComponent(child)
                if full.path.hasPrefix(AppDirectories.appSupport.path) { continue }
                if ProtectedPaths.protectionReason(for: full) != nil { continue }
                let key = full.standardizedFileURL.path
                guard !seen.contains(key) else { continue }
                seen.insert(key)

                // 解析 plist：Label / Disabled / RunAtLoad
                guard let data = try? Data(contentsOf: full),
                      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                    MacLog.service.debugPub("[启动项] plist 解析失败，跳过：\(full.path)")
                    continue
                }
                let label = (plist["Label"] as? String) ?? full.deletingPathExtension().lastPathComponent
                let disabled = (plist["Disabled"] as? Bool) ?? false
                let appName = Self.inferAppName(label: label, path: full)
                entries.append(LaunchItemEntry(path: full, domain: domain, label: label, appName: appName, isEnabled: !disabled))
            }
        }

        // 按应用聚合
        var byApp: [String: [LaunchItemEntry]] = [:]
        for entry in entries {
            byApp[entry.appName, default: []].append(entry)
        }
        let groups = byApp
            .map { LaunchAppGroup(appName: $0.key, entries: $0.value.sorted { $0.domain.rawValue < $1.domain.rawValue }) }
            .sorted { $0.entries.count > $1.entries.count }

        MacLog.service.infoPub("[启动项] 扫描完成：\(entries.count) 项，聚合 \(groups.count) 个应用，耗时 \(String(format: "%.2f", Date().timeIntervalSince(startTime))) 秒")
        return groups
    }

    /// 从 Label / 路径推断应用名（取 bundle id 最后一段；带 .app 的路径取应用名）
    static func inferAppName(label: String, path: URL) -> String {
        let lastSegment = label.split(separator: ".").last.map(String.init) ?? label
        let candidate = lastSegment.isEmpty ? label : lastSegment
        // 简单清洗：去掉常见后缀
        let cleaned = candidate
            .replacingOccurrences(of: "Launcher", with: "")
            .replacingOccurrences(of: "Updater", with: "")
            .replacingOccurrences(of: "Helper", with: "")
        return cleaned.isEmpty ? label : cleaned
    }

    /// 设置启用状态（写 plist Disabled 字段；系统域走管理员提权 PlistBuddy）
    /// - Returns: 失败的路径说明（中文）
    public func setEnabled(_ enabled: Bool, for entries: [LaunchItemEntry]) async -> [String] {
        var failures: [String] = []
        let userEntries = entries.filter { $0.domain == .user }
        let systemEntries = entries.filter { $0.domain != .user }

        // 用户域：直接写 plist
        for entry in userEntries {
            if let error = Self.writeDisabled(enabled, to: entry.path) {
                failures.append("entry.path.lastPathComponent：\(error)")
            } else {
                MacLog.service.infoPub("[启动项] 用户域开关：\(entry.label) → \(enabled ? "启用" : "禁用")")
            }
        }

        // 系统域：提权 PlistBuddy（Disabled 字段存在则 Set，不存在则 Add）
        if !systemEntries.isEmpty {
            let value = enabled ? "false" : "true"
            let commands = systemEntries.map { entry -> String in
                let path = entry.path.path
                return "/usr/libexec/PlistBuddy -c 'Set :Disabled \(value)' '\(path)' 2>/dev/null || /usr/libexec/PlistBuddy -c 'Add :Disabled bool \(value)' '\(path)'"
            }
            do {
                _ = try await PrivilegedMover.runAdminCommand(commands.joined(separator: " && "))
                for entry in systemEntries {
                    MacLog.service.infoPub("[启动项] 系统域开关：\(entry.label) → \(enabled ? "启用" : "禁用")")
                }
            } catch {
                failures.append("系统域启动项设置失败：\(error.localizedDescription)")
            }
        }

        if !enabled {
            MacLog.service.infoPub("[启动项] 提示：禁用将在重启/重新登录后生效")
        }
        return failures
    }

    /// 写单个 plist 的 Disabled 字段（用户域）
    static func writeDisabled(_ disabled: Bool, to url: URL) -> String? {
        do {
            guard let data = try? Data(contentsOf: url),
                  var plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                return "plist 读取失败"
            }
            plist["Disabled"] = disabled
            let out = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try out.write(to: url, options: .atomic)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// 移除启动项（入恢复区；系统域提权）—— 展开详情里的单项操作
    public func remove(entries: [LaunchItemEntry], restoreBin: RestoreBin) async -> CleanExecutionResult {
        let items = entries.map { LaunchItem(path: $0.path, isSystemDomain: $0.domain != .user) }
        let remover = LaunchItemRemover()
        return await remover.remove(items: items, restoreBin: restoreBin)
    }
}


/// 旧移除接口使用的轻量模型（路径 + 是否系统域）
public struct LaunchItem: Hashable, Sendable {
    public let path: URL
    public let isSystemDomain: Bool

    public init(path: URL, isSystemDomain: Bool) {
        self.path = path
        self.isSystemDomain = isSystemDomain
    }
}

/// 单条移除实现
final class LaunchItemRemover {
    func remove(items: [LaunchItem], restoreBin: RestoreBin) async -> CleanExecutionResult {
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
