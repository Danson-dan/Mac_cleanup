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
    public var matchTokens: [String] {
        var tokens: Set<String> = []
        let bundleLower = bundleID.lowercased()
        let execLower = executableName.lowercased()
        let displayLower = displayName.lowercased()
        let execNoSpace = execLower.replacingOccurrences(of: " ", with: "")
        let displayNoSpace = displayLower.replacingOccurrences(of: " ", with: "")
        if !bundleLower.isEmpty { tokens.insert(bundleLower) }
        if !execLower.isEmpty { tokens.insert(execLower) }
        if !displayLower.isEmpty { tokens.insert(displayLower) }
        if !execNoSpace.isEmpty { tokens.insert(execNoSpace) }
        if !displayNoSpace.isEmpty { tokens.insert(displayNoSpace) }
        return Array(tokens)
    }
}
