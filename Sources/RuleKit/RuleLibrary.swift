/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 规则库加载器 —— 内置 JSON（Bundle 资源）+ 用户自定义目录（~/Library/Application Support/MacClear/CustomRules）。
 *               自定义规则按 id 覆盖内置规则，实现"热更新规则不动代码"。
 *               注意：规则文件损坏时记录错误并跳过该文件，不让一个坏文件拖垮整个产品。
 */

import Foundation
import os
import MacClearCore

/// 规则库
public struct RuleLibrary: Sendable {
    /// 全部生效规则（内置 + 自定义覆盖）
    public let rules: [CleanupRule]

    /// 加载内置规则 + 自定义覆盖
    public static func load() -> RuleLibrary {
        var merged: [CleanupRule] = []
        var byID: [String: Int] = [:]

        // 1. 内置规则
        if let url = Bundle.module.url(forResource: "builtin_rules", withExtension: "json") {
            do {
                let data = try Data(contentsOf: url)
                let builtin = try JSONDecoder().decode([CleanupRule].self, from: data)
                for rule in builtin {
                    if byID[rule.id] != nil {
                        MacLog.rules.errorPub("[规则引擎] 内置规则 id 重复，跳过：\(rule.id)")
                        continue
                    }
                    byID[rule.id] = merged.count
                    merged.append(rule)
                }
                MacLog.rules.infoPub("[规则引擎] 内置规则加载成功：\(builtin.count) 条")
            } catch {
                MacLog.rules.faultPub("[规则引擎] 内置规则解析失败：\(error.localizedDescription)")
            }
        } else {
            MacLog.rules.faultPub("[规则引擎] 找不到内置规则文件 builtin_rules.json")
        }

        // 2. 用户自定义规则目录（按 id 覆盖）
        let customDir = AppDirectories.customRulesDir
        let fm = FileManager.default
        if let files = try? fm.contentsOfDirectory(atPath: customDir.path) {
            for file in files where file.hasSuffix(".json") {
                let url = customDir.appendingPathComponent(file)
                do {
                    let data = try Data(contentsOf: url)
                    let customs = try JSONDecoder().decode([CleanupRule].self, from: data)
                    for rule in customs {
                        if let index = byID[rule.id] {
                            merged[index] = rule
                            MacLog.rules.infoPub("[规则引擎] 自定义规则覆盖内置：\(rule.id)")
                        } else {
                            byID[rule.id] = merged.count
                            merged.append(rule)
                            MacLog.rules.infoPub("[规则引擎] 新增自定义规则：\(rule.id)")
                        }
                    }
                } catch {
                    MacLog.rules.errorPub("[规则引擎] 自定义规则文件解析失败，跳过：\(file)，错误：\(error.localizedDescription)")
                }
            }
        }

        return RuleLibrary(rules: merged)
    }

    /// 按类别取规则
    public func rules(in category: CleanCategory) -> [CleanupRule] {
        rules.filter { $0.category == category }
    }
}
