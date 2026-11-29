/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 统一日志出口 —— 基于 os.Logger，按模块分 category。
 *               约定：所有日志消息必须中文并带模块前缀（如"[扫描引擎]"），
 *               关键节点、业务流转、错误都必须有日志，便于后期用 Console.app 按子系统过滤排查。
 *               注意：拼接好的完整字符串走 infoPub/debugPub/errorPub（public 隐私），保证 Console 里可见。
 */

import Foundation
import os

/// 全局日志出口
public enum MacLog {
    private static let subsystem = "com.danson.macclean"

    /// 核心模块（公共类型、保护路径判定等）
    public static let core = Logger(subsystem: subsystem, category: "core")
    /// 受管废纸篓（恢复区）
    public static let restore = Logger(subsystem: subsystem, category: "restore")
    /// 规则引擎
    public static let rules = Logger(subsystem: subsystem, category: "rules")
    /// 扫描引擎
    public static let scanner = Logger(subsystem: subsystem, category: "scanner")
    /// AI Agent 目录扫描
    public static let agent = Logger(subsystem: subsystem, category: "agent")
    /// 应用卸载
    public static let uninstall = Logger(subsystem: subsystem, category: "uninstall")
    /// 哈希计算（去重/相似图）
    public static let hash = Logger(subsystem: subsystem, category: "hash")
    /// 业务编排服务
    public static let service = Logger(subsystem: subsystem, category: "service")
    /// GUI 应用
    public static let app = Logger(subsystem: subsystem, category: "app")
    /// 命令行工具
    public static let cli = Logger(subsystem: subsystem, category: "cli")
}

public extension Logger {
    /// 记录 info 级日志（public 隐私，Console 可见完整内容）
    func infoPub(_ message: String) {
        info("\(message, privacy: .public)")
    }

    /// 记录 debug 级日志（public 隐私）
    func debugPub(_ message: String) {
        debug("\(message, privacy: .public)")
    }

    /// 记录 error 级日志（public 隐私）
    func errorPub(_ message: String) {
        error("\(message, privacy: .public)")
    }

    /// 记录 fault 级日志（public 隐私，用于不应发生的内部错误）
    func faultPub(_ message: String) {
        fault("\(message, privacy: .public)")
    }
}
