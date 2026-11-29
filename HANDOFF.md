# HANDOFF — 工作交接记录

> **约定**：每次工作结束前必须更新本文件，记录：正在做什么、完成了什么、卡在哪里、下一步计划、踩过哪些坑。
> 目的：任何会话（包括未来的 AI 助手）读完本文件即可无缝继续。

---

## 2026-11-29 · 会话 3（当前）

**正在做什么**：v0.1.0 全量开发收官（M0→M4 全部完成）。

**已完成**：
- **M0 核心层**：MacClearCore（模型/安全等级/保护区/中文日志）、RestoreKit（受管废纸篓）、RuleKit（17 条内置规则 JSON 引擎）、ScannerKit（元数据扫描）
- **M1 卸载**：UninstallKit（应用发现 + 20 位置残留匹配三策略）、卸载全流程（优雅退出→plist 备份→入恢复区→系统域提权）、卸载 UI
- **M2 AI 模块（核心差异化）**：AgentRegistryKit（15 个 AI 工具注册表、5 种清理模式）、AI 缓存页、大文件页；CLI `ai` 真机实测 11 条规则命中 3.3GB
- **M3 去重与图片**：HashKit（部分指纹/全量 SHA256/dHash）、重复文件三阶段管线、相似图聚类、截图清理、双页面 UI
- **M4 打磨**：菜单栏常驻（磁盘余量 + 一键快速清理）、release 打包（`Scripts/make_app.sh`，ad-hoc 签名）
- **测试**：40 个 Swift Testing 单元测试全绿
- **文档**：README/CHANGELOG/HANDOFF 同步至交付状态
- 应用已在本机运行（dist/MacClear.app，release 构建）

**卡在哪里**：
- GitHub 推送仍无凭证（无 gh CLI/SSH key）。待推送提交累积在本地 main 分支，用户执行 `git push origin main` 或配好凭证后推送

**下一步计划**（v0.2 方向）：
1. 推送代码后补 CI（GitHub Actions: build + test）
2. SMAppService 特权 helper 替代 osascript 提权
3. AI 规则 JSON 外置 + 远程热更新；照片图库 PhotoKit 接入
4. App 图标、Developer ID 签名公证、Homebrew Cask 发布

**踩过的坑（下次不要再踩）**：
1. **SwiftPM internal 跨模块不可见**：多模块包中默认访问级别是模块级隔离，跨模块类型/成员必须显式 `public`（连 init 也要）
2. **Swift 块注释嵌套**：`/** */` 注释里出现 `/*`（如路径 `Caches/*`）会开启嵌套注释导致外层未闭合
3. **bash 变量后接全角字符**：`$CONFIGURATION）` 中全角括号字节被并入变量名导致 unbound，必须写 `${CONFIGURATION}`
4. **CLT 无 XCTest**：Swift Testing（`import Testing`）随工具链提供，测试统一用它
5. **URL.standardizedFileURL 目录带尾斜杠**（`/Applications/`），路径比较前必须去尾斜杠并统一小写
6. **保护区大小写匹配**：macOS 大小写不敏感，前缀表与路径必须同侧小写再比较（曾漏放行 /System/Library）
7. **Optional 与枚举 member 直接比较**（`status != .current`）推断失败，先 `if let` 绑定
8. **tuple 元素调 sorted** 走错 sorted(using:) 重载，先 map 拆元组
9. **部分指纹设计**：小文件必须整文件哈希（与全量一致），大文件首尾采样要掺文件大小防碰撞 —— 测试抓出来的
10. **Edit 工具做"无操作"替换有风险**：曾把注释与函数声明挤到同一行
11. **安全检查顺序**：保护区校验必须先于存在性检查（不存在的保护路径也不能放行）

---

## 2026-11-29 · 会话 1-2（历史）

- 项目立项、竞品调研（Mole/Pearcleaner/Czkawka）、DESIGN.md v0.1、仓库接入 GitHub（GPL-3.0）、README/CHANGELOG/HANDOFF 建立、编码规范确定（中文注释/@Author 文件头/完善日志/先思路后代码）
- 本机实测数据：~/.cache 9.7G（uv 4.9G/codex-runtimes 3.5G）、npm 8.1G、Docker 55G、codex 1.2G、cursor 1.5G、zcode 1.8G
