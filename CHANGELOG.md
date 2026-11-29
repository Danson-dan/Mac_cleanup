# Changelog

本项目所有显著变更记录在此文件中。
格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [Unreleased]

## [0.2.0] - 2026-11-29

### 新增
- **全新视觉**：参照设计稿重构 —— 左侧蓝紫渐变品牌栏（logo / 六边形主视觉 / 标语 / 渐变「开始扫描」CTA）+ 右侧深空背景双列玻璃卡片网格，全局暗色外观
- **扫描进度体验**：所有扫描改为手动点击触发，扫描中显示进度面板 + 终端风格实时滚动状态行（规则求值 / 大小测量 / 三阶段哈希 / 感知哈希全链路进度回调）
- **应用图标**：设计稿 PNG → macOS 规范 squircle → AppIcon.icns 全尺寸接入打包
- 侧栏「轻量清理」一键入口（清理 safe 级垃圾，入恢复区可还原）
- 首页磁盘用量条 + 页脚标语；二级页统一头部（返回 + 标题 + 副标题）

### 变更
- **产品更名 MacClear → MacClean**（包名、CLI `macclean`、bundle id `com.danson.macclean`、日志子系统）
- 图标调整：概览改主页图标、大文件改「文件 + Big」组合图标；各模块专属强调色
- 卸载页改为自定义双栏布局 + 内嵌搜索框；列表透明化适配暗色

### 移除
- 独立概览仪表盘页（由首页网格 + 顶部磁盘用量条替代）

## [0.1.0] - 2026-11-29

### 新增
- **产品/技术设计**：`DESIGN.md`（竞品调研 Mole/Pearcleaner/Czkawka、8 模块设计、三级安全分类、M0-M4 里程碑）
- **MacCleanCore**：CleanItem 统一模型、SafetyLevel 三级安全等级、ProtectedPaths 系统保护区硬防线、os.Logger 中文日志（子系统 `com.danson.macclean`）
- **RestoreKit 受管废纸篓**：moveIn/copyIn 双语义、原子清单、重名避让、单条还原、30 天过期清理
- **RuleKit 规则引擎**：JSON 外置规则（17 条内置：缓存/日志/Xcode/npm/uv/浏览器/废纸篓）、~ 展开与末层通配、年龄/运行应用/排除项过滤、用户自定义规则覆盖
- **ScannerKit 扫描引擎**：元数据级遍历（AsyncStream 进度/取消）、iCloud 占位检测、并发目录测量
- **UninstallKit 卸载引擎**：三目录应用发现、20 位置残留匹配（宽松/容器严格/plist 约束三策略）
- **AgentRegistryKit（核心差异化）**：15 个 AI 工具目录注册表（Claude Code/Codex/Cursor/ZCode/Gemini/Aider/Ollama/HuggingFace/LM Studio/Claude 桌面端/ChatGPT/Playwright/Puppeteer/MCP），五种清理模式（整路径/按龄过滤/Electron 缓存/旧版本保留当前/模型权重）
- **HashKit**：部分指纹（小文件整哈希/大文件首尾采样+大小防碰撞）、流式 SHA256 全量哈希、dHash 感知哈希 + 汉明距离
- **MacCleanServices**：系统清理/AI 缓存/大文件/重复文件/图片管理/卸载六大全编排服务、白名单、osascript 管理员提权暂存
- **GUI（SwiftUI）**：概览仪表盘、系统清理、AI 缓存、应用卸载、大文件（QuickLook）、重复文件、图片管理（缩略图网格）、恢复站、设置页、菜单栏常驻（快速清理）
- **CLI `macclean`**：overview / scan / ai / clean / restore(list/undo/purge) 子命令
- **测试**：40 个 Swift Testing 单元测试（保护区/恢复区/规则/扫描/卸载匹配/哈希）
- **工程**：`Scripts/make_app.sh` 打包 .app（ad-hoc 签名）、`.gitignore`、GPL-3.0

### 安全修复（测试驱动发现）
- 保护区判定大小写不一致漏洞（`/System/Library/*` 曾被放行）
- 目录 URL 尾斜杠导致保护节点漏判
- 部分指纹中等文件尾部差异漏检、小文件与全量哈希不一致
