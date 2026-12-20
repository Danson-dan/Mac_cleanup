/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 已安装应用模型 —— 卸载模块的核心身份信息。
 *               bundleID / 可执行名 / 显示名构成"身份指纹"，残留匹配全靠它。
 */

import Foundation

/// 已安装的应用
public struct InstalledApp: Identifiable, Hashable, Sendable {
    /// 以路径为唯一标识
    public var id: String { path.standardizedFileURL.path }

    /// 应用 .app 路径
    public let path: URL
    /// Bundle ID（如 com.tencent.xinWeChat）
    public let bundleID: String
    /// 显示名（如 微信 / WeChat）
    public let displayName: String
    /// 可执行名（如 WeChat）
    public let executableName: String
    /// 是否系统应用（/System/Applications 下，不可卸载）
    public let isSystem: Bool

    public init(path: URL, bundleID: String, displayName: String, executableName: String, isSystem: Bool) {
        self.path = path
        self.bundleID = bundleID
        self.displayName = displayName
        self.executableName = executableName
        self.isSystem = isSystem
    }

    /// 用于残留匹配的身份 token 集合（全部小写、去空格变体）
    /// 准确性约束：只保留长度 >= 4 的 token —— 短 token（如 "app"/"go"/"ai"）区分度低，
    /// 会误匹配大量无关文件（如 "app" 命中 "AppleSomething"）。bundle ID 始终保留（最具区分度）。
    public var matchTokens: [String] {
        var tokens: Set<String> = []
        let bundleLower = bundleID.lowercased()
        let execLower = executableName.lowercased()
        let displayLower = displayName.lowercased()
        let execNoSpace = execLower.replacingOccurrences(of: " ", with: "")
        let displayNoSpace = displayLower.replacingOccurrences(of: " ", with: "")
        for token in [execLower, displayLower, execNoSpace, displayNoSpace] where token.count >= 4 {
            tokens.insert(token)
        }
        if !bundleLower.isEmpty { tokens.insert(bundleLower) }
        return Array(tokens)
    }
}
