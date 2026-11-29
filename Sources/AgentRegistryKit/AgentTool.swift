/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: AI Agent 工具目录注册表 —— 本产品的核心差异化资产。
 *               内置 Claude Code / Codex / Cursor / Ollama / HuggingFace 等工具的目录规则，
 *               每条规则带安全等级、清理模式与中文说明。
 *               三条硬约束（设计文档第 3.2 节）：
 *               1. 会话/记忆/配置类 = danger 级默认锁死；2. 模型权重 = review + 明示重下成本；
 *               3. sqlite/被占用文件先检测占用再清。
 */

import Foundation
import MacClearCore

/// 清理模式（决定扫描器如何把规则翻译成清理目标）
public enum AgentCleanMode: Sendable, Hashable {
    /// 整个路径直接清理
    case wholePath
    /// 按文件年龄过滤：只清理超过 N 天未修改的文件（递归收集）
    case ageFiltered(minDays: Int)
    /// Electron 应用缓存：只清理指定缓存子目录
    case electronCaches(subdirs: [String])
    /// 旧版本清理：保留当前符号链接指向的版本，清理其余
    case oldVersionsKeepCurrent
    /// 模型权重：清理权重文件（重下成本高，review 级 + 强提示）
    case modelWeights
}

/// AI 工具分类
public enum AgentToolCategory: String, Sendable, CaseIterable {
    case codingAgent = "编码 Agent"
    case localModel = "本地模型"
    case desktopApp = "AI 桌面端"
    case automation = "浏览器自动化"
    case mcpCache = "MCP 与工具缓存"
}

/// 单条 AI 工具路径规则
public struct AgentPathRule: Sendable {
    /// 规则 id（全局唯一，如 claude-code.projects）
    public let id: String
    /// 目标路径（支持 ~ 展开）
    public let path: String
    /// 清理模式
    public let mode: AgentCleanMode
    /// 安全等级
    public let safety: SafetyLevel
    /// 中文说明（用户可见）
    public let note: String
    /// 这些应用运行中时禁止清理
    public let appsMustNotRun: [String]

    public init(id: String, path: String, mode: AgentCleanMode, safety: SafetyLevel, note: String, appsMustNotRun: [String] = []) {
        self.id = id
        self.path = path
        self.mode = mode
        self.safety = safety
        self.note = note
        self.appsMustNotRun = appsMustNotRun
    }
}

/// 一个 AI 工具
public struct AgentTool: Sendable {
    /// 工具 id
    public let id: String
    /// 中文名
    public let name: String
    /// SF Symbol
    public let symbol: String
    /// 分类
    public let category: AgentToolCategory
    /// 路径规则
    public let rules: [AgentPathRule]

    public init(id: String, name: String, symbol: String, category: AgentToolCategory, rules: [AgentPathRule]) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.category = category
        self.rules = rules
    }
}

/// 内置 AI 工具注册表（数据来源于竞品调研 + 本机实测，见 DESIGN.md 第 3.2 节）
public enum AgentRegistry {

    /// Electron 系应用的通用缓存子目录
    static let electronCacheSubdirs = ["Cache", "Code Cache", "GPUCache", "DawnGraphiteCache", "DawnWebGPUCache", "ShaderCache"]

    /// 全部内置工具
    public static let tools: [AgentTool] = [

        // MARK: - 编码 Agent

        AgentTool(id: "claude-code", name: "Claude Code", symbol: "chevron.left.forwardslash.chevron.right", category: .codingAgent, rules: [
            AgentPathRule(id: "claude-code.projects", path: "~/.claude/projects", mode: .ageFiltered(minDays: 14), safety: .review, note: "历史会话记录（含 base64 截图，实测单机可超 10GB）；memory 子目录不会被动"),
            AgentPathRule(id: "claude-code.shell-snapshots", path: "~/.claude/shell-snapshots", mode: .wholePath, safety: .safe, note: "Shell 快照缓存，可重建"),
            AgentPathRule(id: "claude-code.statsig", path: "~/.claude/statsig", mode: .wholePath, safety: .safe, note: "遥测缓存，可重建"),
            AgentPathRule(id: "claude-code.todo", path: "~/.claude/todo", mode: .wholePath, safety: .safe, note: "会话任务列表缓存"),
            AgentPathRule(id: "claude-code.downloads", path: "~/.claude/downloads", mode: .wholePath, safety: .safe, note: "下载缓存"),
            AgentPathRule(id: "claude-code.versions", path: "~/.local/share/claude/versions", mode: .oldVersionsKeepCurrent, safety: .safe, note: "旧版本二进制（保留当前符号链接指向的版本）"),
            AgentPathRule(id: "claude-code.worktrees", path: "~/.claude/worktrees", mode: .wholePath, safety: .review, note: "Agent 工作树检出；先确认无未合并代码（建议 git worktree prune）")
        ]),

        AgentTool(id: "codex", name: "Codex CLI", symbol: "terminal", category: .codingAgent, rules: [
            AgentPathRule(id: "codex.sessions", path: "~/.codex/sessions", mode: .ageFiltered(minDays: 14), safety: .review, note: "会话 JSONL 日志（实测单机曾 26GB）"),
            AgentPathRule(id: "codex.archived-sessions", path: "~/.codex/archived_sessions", mode: .ageFiltered(minDays: 7), safety: .safe, note: "已归档会话日志"),
            AgentPathRule(id: "codex.packages", path: "~/.codex/packages", mode: .wholePath, safety: .review, note: "运行时包缓存（实测 587MB，可重下）"),
            AgentPathRule(id: "codex.computer-use", path: "~/.codex/computer-use", mode: .wholePath, safety: .safe, note: "computer-use 缓存（实测 65MB）")
        ]),

        AgentTool(id: "cursor", name: "Cursor", symbol: "cursorarrow.click.2", category: .codingAgent, rules: [
            AgentPathRule(id: "cursor.electron-caches", path: "~/Library/Application Support/Cursor", mode: .electronCaches(subdirs: electronCacheSubdirs), safety: .safe, note: "Chromium/Electron 缓存（退出 Cursor 后可清，实测 3.5GB 级）", appsMustNotRun: ["Cursor"]),
            AgentPathRule(id: "cursor.computer-use-sidecar", path: "~/.cursor/computer-use-sidecar", mode: .wholePath, safety: .safe, note: "computer-use 附带缓存")
        ]),

        AgentTool(id: "zcode", name: "ZCode", symbol: "sparkles.rectangle.stack", category: .codingAgent, rules: [
            AgentPathRule(id: "zcode.preinstalled-tools", path: "~/.zcode/preinstalled-tools", mode: .wholePath, safety: .review, note: "预装工具缓存（实测 1.6GB；删除后按需重新下载）")
        ]),

        AgentTool(id: "gemini-cli", name: "Gemini CLI", symbol: "diamond", category: .codingAgent, rules: [
            AgentPathRule(id: "gemini.tmp", path: "~/.gemini/tmp", mode: .wholePath, safety: .safe, note: "临时缓存")
        ]),

        AgentTool(id: "aider", name: "Aider", symbol: "text.and.command.macwindow", category: .codingAgent, rules: [
            AgentPathRule(id: "aider.history", path: "~/.aider.chat.history", mode: .wholePath, safety: .review, note: "聊天历史记录文件")
        ]),

        // MARK: - 本地模型

        AgentTool(id: "ollama", name: "Ollama", symbol: "cylinder.split.1x2", category: .localModel, rules: [
            AgentPathRule(id: "ollama.models", path: "~/.ollama/models", mode: .modelWeights, safety: .review, note: "模型权重（删除后需重新下载；官方命令 ollama rm 更安全）")
        ]),

        AgentTool(id: "huggingface", name: "HuggingFace", symbol: "face.smiling", category: .localModel, rules: [
            AgentPathRule(id: "huggingface.hub", path: "~/.cache/huggingface/hub", mode: .modelWeights, safety: .review, note: "模型快照缓存（实测单机可超 120GB；可用 hf cache delete-cache 精细管理）")
        ]),

        AgentTool(id: "lmstudio", name: "LM Studio", symbol: "square.grid.2x2", category: .localModel, rules: [
            AgentPathRule(id: "lmstudio.models", path: "~/.lmstudio/models", mode: .modelWeights, safety: .review, note: "模型权重（建议在 LM Studio 内管理）")
        ]),

        // MARK: - AI 桌面端

        AgentTool(id: "claude-desktop", name: "Claude 桌面端", symbol: "desktopcomputer", category: .desktopApp, rules: [
            AgentPathRule(id: "claude-desktop.caches", path: "~/Library/Application Support/Claude", mode: .electronCaches(subdirs: electronCacheSubdirs), safety: .safe, note: "Electron 缓存（退出 Claude 后可清）", appsMustNotRun: ["Claude"]),
            AgentPathRule(id: "claude-desktop.system-cache", path: "~/Library/Caches/com.anthropic.claudefordesktop", mode: .wholePath, safety: .safe, note: "系统缓存目录")
        ]),

        AgentTool(id: "chatgpt-desktop", name: "ChatGPT 桌面端", symbol: "desktopcomputer.and.arrow.down", category: .desktopApp, rules: [
            AgentPathRule(id: "chatgpt.cache", path: "~/Library/Caches/com.openai.chat", mode: .wholePath, safety: .safe, note: "应用缓存", appsMustNotRun: ["ChatGPT"])
        ]),

        // MARK: - 浏览器自动化

        AgentTool(id: "playwright", name: "Playwright", symbol: "play.rectangle", category: .automation, rules: [
            AgentPathRule(id: "playwright.browsers", path: "~/.cache/ms-playwright", mode: .wholePath, safety: .safe, note: "浏览器内核（实测 583MB，可重下）")
        ]),

        AgentTool(id: "puppeteer", name: "Puppeteer", symbol: "theatermasks", category: .automation, rules: [
            AgentPathRule(id: "puppeteer.browsers", path: "~/.cache/puppeteer", mode: .wholePath, safety: .safe, note: "浏览器内核（实测 502MB，可重下）")
        ]),

        // MARK: - MCP 与工具缓存

        AgentTool(id: "mcp-caches", name: "MCP 服务器缓存", symbol: "server.rack", category: .mcpCache, rules: [
            AgentPathRule(id: "mcp.codebase-memory", path: "~/.cache/codebase-memory-mcp", mode: .wholePath, safety: .safe, note: "代码库索引缓存（实测 438MB，可重建）")
        ])
    ]
}
