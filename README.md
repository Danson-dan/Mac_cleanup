# MacClean

> 开源、安全优先的 macOS 垃圾清理 & 应用卸载工具 —— 为 AI Agent 时代设计。

## 为什么做这个

市面上的清理工具（CleanMyMac、AppCleaner、各类开源替代品）的清理规则停留在 Web 时代。
开发者机器上真正吃掉几十 GB 的是 AI 工具：Claude Code 会话记录、Codex 运行时、Cursor 扩展缓存、
HuggingFace/Ollama 模型、Playwright/Puppeteer 浏览器内核、MCP 缓存……
**没有任何一款工具系统化覆盖这些目录** —— 这就是 MacClean 要解决的事。

## ✨ 功能（v0.4.0 已全部实现）

| 模块 | 说明 | 状态 |
|---|---|---|
| 📊 概览仪表盘 | 磁盘环形图 + 系统垃圾快速估算 + 模块入口 | ✅ |
| 🧹 系统垃圾清理 | 17 条内置规则（缓存/日志/Xcode/npm/uv/浏览器…），规则 JSON 外置可热更新 | ✅ |
| 🤖 AI 缓存清理 | **核心差异化**：15 个 AI 工具注册表（Claude Code/Codex/Cursor/ZCode/Ollama/HF/Playwright/MCP…），5 种清理模式，占用检测 | ✅ |
| 📦 应用卸载 | 三目录应用发现 + 20 位置残留匹配（3 种策略）+ plist 备份 + 全流程可还原 | ✅ |
| 📁 大文件扫描 | 元数据级遍历，阈值可选（50MB~1GB），QuickLook 预览，iCloud 占位自动标记 | ✅ |
| 🔁 重复文件 | 三阶段哈希（尺寸→部分指纹→全量 SHA256），保留建议 | ✅ |
| 🖼️ 图片管理 | dHash 感知哈希相似图聚类 + 截图收集清理，缩略图网格 | ✅ |
| 🗑️ 恢复站 | 所有删除先入受管废纸篓，保留 30 天，单条还原 | ✅ |
| 🚀 启动项管理 | 按应用聚合表格、启用状态徽章、组级开关（写 plist）、单项移除可还原 | ✅ |
| 📈 系统信息条 | CPU/内存占用实时显示，温度/风扇接入中 | ✅ |
| 🎄 冬季彩蛋特效 | 全屏飘雪、窗口顶部积雪（抖动掉落）、屏幕雪地+挖雪机开路 | ✅ |
| 🧷 菜单栏常驻 | 磁盘余量显示 + 一键快速清理安全垃圾 | ✅ |
| ⌨️ CLI | `macclean overview/scan/ai/clean/restore` 全套子命令 | ✅ |

**安全模型**：三级安全分类（✅ safe 默认勾选 / ⚠️ review 默认不勾 / 🔒 danger 设置中解锁）→ 白名单最高优先级 → 系统保护区硬防线（SIP/系统目录/主目录）→ 全部删除进恢复区 30 天可还原 → Preferences 删除前自动备份 → 全量中文审计日志（Console.app 过滤 `com.danson.macclean`）。

## 🧰 技术栈

- Swift 6.1（SwiftPM 多模块），原生 macOS 14+，零第三方依赖，当前版本 v0.4.0
- 模块：`MacCleanCore` / `RestoreKit` / `RuleKit` / `ScannerKit` / `UninstallKit` / `AgentRegistryKit` / `HashKit` / `MacCleanServices` + GUI/CLI 双入口
- os.Logger 中文结构化日志；CryptoKit SHA256；自实现 dHash 感知哈希
- 40 个 Swift Testing 单元测试

## 🚀 构建运行

```bash
# 依赖：Command Line Tools 或完整 Xcode（Swift 5.10+）
swift build                      # 构建
swift test                       # 测试（40 个）
bash Scripts/make_app.sh release # 打包 dist/MacClean.app（ad-hoc 签名）
open dist/MacClean.app           # 运行
.build/debug/macclean scan       # CLI 扫描预览
```

## 🗺️ 后续路线

- SMAppService 特权 helper 替代 osascript 提权（正式分发前）
- AI 规则 JSON 外置 + 远程热更新
- 照片图库（PhotoKit）接入、连拍识别
- App 图标 / Developer ID 签名公证 / Homebrew Cask 发布

## 📖 文档

- [DESIGN.md](DESIGN.md) — 产品/技术设计（竞品调研、模块设计、安全体系、架构）
- [HANDOFF.md](HANDOFF.md) — 工作交接记录（每次更新）
- [CHANGELOG.md](CHANGELOG.md) — 版本变更记录

## License

[GPL-3.0](LICENSE)
