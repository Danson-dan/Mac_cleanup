/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 路径展开与通配匹配工具 —— 规则路径（如 ~/Library/Caches 下的子项）统一在这里展开和匹配。
 *               注意：只支持最后一层通配（* 和 ?），不做深层 glob，保证行为可预期。
 */

import Foundation

/// 路径展开工具
public enum PathExpander {

    /// 展开规则路径中的 ~ 和 $HOME，返回绝对路径字符串
    public static func expand(_ rawPath: String) -> String {
        var path = rawPath
        if path.hasPrefix("~") {
            // 处理 "~" 与 "~/xxx"，还有用户写 "~/Library" 的各种形式
            if path == "~" || path.hasPrefix("~/") {
                path = NSHomeDirectory() + path.dropFirst()
            }
        }
        if path.contains("$HOME") {
            path = path.replacingOccurrences(of: "$HOME", with: NSHomeDirectory())
        }
        return path
    }

    /// 末层通配匹配：pattern 支持 * 与 ?
    /// - Parameters:
    ///   - pattern: 含通配符的文件名模式
    ///   - text: 待匹配文件名
    public static func matchGlob(pattern: String, text: String) -> Bool {
        // 简化实现：转成正则（* -> 任意串，? -> 单字符），其余字符转义
        var regexString = "^"
        for char in pattern {
            switch char {
            case "*": regexString += ".*"
            case "?": regexString += "."
            default: regexString += NSRegularExpression.escapedPattern(for: String(char))
            }
        }
        regexString += "$"
        return text.range(of: regexString, options: .regularExpression) != nil
    }

    /// 判断路径字符串是否包含通配符
    public static func containsGlob(_ path: String) -> Bool {
        path.contains("*") || path.contains("?")
    }
}
