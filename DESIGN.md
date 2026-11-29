# MacClean — Mac 垃圾清理 & 应用卸载工具 产品/技术设计

> 版本 v0.1 草案 · 2026-11-29
> 状态：待评审

---

## 1. 产品定位

**一句话**：开源、安全优先的 Mac 清理与卸载工具，面向"装了一堆 AI 工具"的开发者和重度用户。

**核心差异化（为什么做这个）**：
现有开源/免费竞品（Pearcleaner、Mole、AppCleaner）的规则停留在 Web 时代——浏览器缓存、Xcode、npm。
**没有任何一款系统化覆盖 AI Agent 时代的目录**。示例数据（演示用例）：

| 目录 | 占用 | 竞品是否有规则 |
|---|---|---|
| `~/Library/Containers/com.docker.docker` | **55 GB** | ❌ |
| `~/.npm`（含 `_npx`） | 8.1 GB | 部分（仅当 dev 清理器） |
| `~/.cache`（uv 4.9G + **codex-runtimes 3.5G** + puppeteer 0.5G） | 9.7 GB | ❌ |
| `~/.codex`（packages 587M、plugins 449M、历史 sqlite） | 1.2 GB | ❌ |
| `~/.cursor`（extensions 1.5G） | 1.5 GB | ❌ |
| `~/.zcode`（preinstalled-tools 1.6G） | 1.8 GB | ❌ |
| `~/.cache/codebase-memory-mcp`（MCP 缓存） | 438 MB | ❌ |

**卖点 = AI Agent 目录规则库**： Claude Code / Codex / Cursor / Gemini CLI / Ollama / HuggingFace / uv / Playwright / MCP 缓存……每条规则带安全等级和"可恢复清理"。

---

## 2. 竞品调研结论

| 项目 | Stars | 技术栈 | 协议 | 借鉴点 | 不做的 |
|---|---|---|---|---|---|
| [Mole](https://github.com/tw93/mole) | 76.5k | Go CLI + Mac App | GPL-3.0 | 模块划分（clean/uninstall/analyze/purge/slim）、白名单、Trash-first | TUI 优先的产品形态 |
| [Pearcleaner](https://github.com/alienator88/pearcleaner) | 15.2k | Swift + SwiftUI | Apache2 + Commons Clause | 残留搜索算法（bundle id + 名称 hash 匹配）、Sentinel（监听废纸篓联动清理）、翻译/架构裁剪 | 项目已停更、功能发散 |
| AppCleaner（闭源免费） | — | — | 闭源 | 拖拽卸载交互范式 | 无 AI/无清理 |
| [Czkawka / Krokiet](https://github.com/qarmin/czkawka) | ~25k | Rust | 开源 | 重复文件两阶段哈希、相似图感知哈希（pHash/dHash） | 直接复用其算法思路 |
| [dupeGuru](https://github.com/arsenetar/dupeguru) | — | Python | 开源 | 图片模糊匹配 | 性能 |
| [PureMac](https://github.com/momenbasel/PureMac) / [MacSai](https://github.com/iliyami/MacSai) / [diskwise](https://github.com/DreamOfXM/diskwise) | — | Swift/SwiftUI | 开源 | 验证了 SwiftUI 做这类产品完全可行 | 功能深度 |

**共识结论**：
1. 原生 Swift + SwiftUI 是 Mac 清理类产品的主流可行栈（Pearcleaner/MacSai/diskwise 均验证）。
2. 安全模型行业标配 = Trash-first + 白名单 + 操作日志；我们在此基础上加**三级安全等级**和**恢复站**。
3. 差异化空间明确：AI Agent 目录 + 图片管理，竞品空白。

---

## 3. 功能模块设计

产品共 8 个模块，侧边栏导航：

```
概览仪表盘 │ 系统垃圾 │ AI 缓存清理 │ 应用卸载 │ 大文件 │ 重复文件 │ 图片管理 │ 恢复站
```

### 3.1 系统垃圾清理（RuleKit 驱动）

规则引擎统一管理，分类：

| 类别 | 示例路径 | 默认安全级 |
|---|---|---|
| 系统缓存/日志 | `~/Library/Caches/*`、`~/Library/Logs/*`、`/private/var/tmp`（需 helper） | ✅ safe |
| 开发工具链 | Xcode DerivedData、iOS DeviceSupport、CoreSimulator Caches、`~/Library/Developer` | ✅ safe |
| 包管理器 | npm（`_npx`/`_cacache`）、pip、uv、yarn、Gradle、CocoaPods、Carthage、go-build、Cargo registry | ✅ safe |
| 浏览器 | Chrome/Safari/Edge 缓存（不含 Cookie/书签/密码） | ✅ safe |
| 构建产物 | `node_modules`、`target`、`.build`、`dist`（按项目目录发现，参考 Mole purge） | ⚠️ review |
| 安装包 | Downloads/Desktop 的 dmg/zip/pkg（参考 Mole installer 模块） | ⚠️ review |
| 废纸篓 | `~/.Trash`、`/Volumes/*/.Trashes` | ✅ safe |

**规则 Schema**（JSON 内置 + 可远程更新，脱胎于 CCleaner 规则模式）：

```yaml
id: uv-cache
category: package-manager
paths: ["~/.cache/uv"]
condition: { app_not_running: [uv, python] }   # 可选前置条件
safety: safe            # safe | review | danger
restore: managed-trash  # 删除方式：受管废纸篓
```

### 3.2 AI Agent 目录扫描 ★核心亮点★

独立模块页"AI 缓存"，按**工具分组展示**（用户认知是"Claude Code 占了 3G"而不是"某个 jsonl 文件"），内置 Agent 注册表：

| 工具 | 扫描路径 | 可清理项 | 安全级 |
|---|---|---|---|
| Claude Code | `~/.claude/projects/*.jsonl`（历史对话，含 base64 截图）、`shell-snapshots/`、`statsig/`、`todo/`、`~/.local/share/claude/versions`（旧二进制） | 超过 N 天的会话、旧版本二进制（保留当前 symlink 指向） | ⚠️ review / ✅ safe |
| Claude Code worktrees | `~/.claude/worktrees` | 提示用 `git worktree` 检查后再清 | ⚠️ review |
| Codex CLI | `~/.codex/sessions`、`archived_sessions`、`logs_*.sqlite`、`packages`、`codex-runtimes`（实测 3.5G） | 旧会话、旧 runtime | ⚠️/✅ |
| Cursor | `~/Library/Application Support/Cursor/{Cache,Code Cache,GPUCache,Dawn*Cache}`、`~/.cursor/extensions`（旧版本扩展） | Electron 缓存（退出后） | ✅ safe；`User/`、`globalStorage`、`workspaceStorage` = 🔒 danger 不碰 |
| ZCode | `~/.zcode/preinstalled-tools`（实测 1.6G）、旧版本目录 | ⚠️ review |
| Gemini/Qwen CLI | `~/.gemini/tmp`、`~/.qwen` | ✅ |
| 本地模型 | Ollama `~/.ollama/models`（引导 `ollama rm`）、LM Studio `~/.lmstudio/models`、HF `~/.cache/huggingface/hub`（引导 `hf cache delete` 语义）、MLX | 模型按大小排序，明确"删了要重新下载" | ⚠️ review |
| MCP/浏览器自动化 | `~/.cache/puppeteer`、`~/.cache/ms-playwright`（浏览器内核）、`~/.cache/codebase-memory-mcp` | ✅ safe（可重下） |
| AI 桌面端 | Claude Desktop `~/Library/Application Support/Claude/{Cache,Code Cache,GPUCache}`、`~/Library/Caches/com.anthropic.claudefordesktop`、ChatGPT `~/Library/Caches/com.openai.chat` | ✅ safe（退出后） |
| 通用 AI 开发缓存 | `~/.cache/uv`（实测 4.9G）、torch、whisper、modelscope | ✅ |
| Docker | `com.docker.docker` 容器数据（实测 55G）→ 引导进 Docker 界面清理，提供磁盘占用可视 + 跳转 | 🔒 特殊：只报告，不直接删 raw 文件 |

**AI 规则的三条硬约束**（来自调研中的翻车案例：agent 误删用户源码）：
1. 任何 agent 的**会话/记忆/配置**（memory、`User/`、auth）= 🔒 danger，默认不可勾选；
2. 模型权重类 = ⚠️ review + 必须显示"重新下载成本"；
3. sqlite/wal/正在被占用的文件先检测占用（lsof/`EBUSY`）再决定能否清。

### 3.3 应用卸载 + 残留扫描

**三种入口**：应用列表（NSMetadataQuery 读全盘 .app）、拖拽 .app 到窗口、右键 Finder 扩展（参考 Pearcleaner）。

**卸载流程**：
1. 读取 `Info.plist`：bundle id、可执行名、显示名 → 生成"身份指纹"；
2. 全路径扫描以下位置做指纹匹配（bundle id 精确 + 名称分词模糊 + Pearcleaner 式 id 片段哈希）：
   - `~/Library/{Application Support, Caches, Preferences, Logs, Saved Application State, HTTPStorages, WebKit, Cookies, Containers, Group Containers, LaunchAgents, Application Scripts, Saved Searches}` 
   - `/Library/{Application Support, LaunchDaemons, LaunchAgents, PrivilegedHelperTools, PreferencePanes, Internet Plug-Ins, Extensions, StartupItems, Receipts}`（需特权 helper）
   - `/private/var/db/receipts`（pkg 记录，`pkgutil --files` 精确清单）
   - `/usr/local/bin`、`/opt/homebrew/bin` 中的关联符号链接
   - 登录项 / SMAppService 注册项 / 系统扩展
3. 结果以**文件树**展示，用户勾选确认（默认全选，danger 项默认不选）；
4. 检测运行中进程 → 请求退出 → 移入受管废纸篓 → plist 写备份（Preferences 的 `.plist` 导出一份到恢复站，支持还原）；
5. PKG 安装的软件走 receipts 清单精确删除。

**孤儿残留扫描**（Orphaned）：先建立"已安装应用身份注册表"，再扫描上述 Library 目录，找出不属于任何已装应用的孤立文件（重装后可复活清理，参考 Pearcleaner）。

**Sentinel 联动**（后期）：FSEvents 监听 `~/.Trash`，有 .app 被拖入时主动提示"顺带清理残留"。

### 3.4 大文件扫描

- 阈值默认 ≥100MB，可调；并发遍历（自定义 `FileManager.enumerator` + `URLResourceValues` 只取元数据，不读内容）；
- 排除：SIP 目录、云占位文件（iCloud dataless，`NSURLUbiquitousItemDownloadingStatusKey`）、符号链接；
- 分类标签：视频/镜像与安装包/归档/模型权重/虚拟机磁盘；
- QuickLook 预览 → 移入恢复站；Docker.raw 这类直接给"去官方界面清理"引导。

### 3.5 重复文件

借鉴 Czkawka 三阶段，保证速度：
1. 按文件大小分组（0 成本）；
2. 同尺寸组做首尾 4KB 部分 xxHash3 预筛；
3. 幸存者全量 xxHash3（可选 SHA256 复核）→ 精确重复组。

保留策略：默认保留"最旧创建时间 / 不在 Trash / 不在备份库"的一个，其余清理；排除照片图库、Time Machine 备份、云盘目录（可配置）。

### 3.6 图片管理

- **相似图片**：缩放到 64×64 → dHash/pHash → 汉明距离聚类（union-find），阈值可调；连拍识别（EXIF 拍摄时间间隔 < 2s 归组）；
- **截图清理**：`Screenshot *.png` 名称模式 + 截图尺寸特征；
- **大图/老图**：按尺寸、年份浏览；重复 HEIC/JPG 转换（可选后期）；
- **照片图库**：通过 PhotoKit 读取（`PHPhotoLibrary` 权限），删除走 `PHAssetChangeRequest.deleteAssets`（进系统"最近删除"，比文件系统删除更安全）；图库外的图片走文件路径。

---

## 4. 安全体系（信任是这类产品的生命线）

| 机制 | 设计 |
|---|---|
| 三级安全分类 | ✅ safe（默认勾选）/ ⚠️ review（默认不勾）/ 🔒 danger（显示但锁住，需在设置里显式解锁） |
| 恢复站 | 删除一律先进**应用自管废纸篓**（`~/Library/Application Support/MacClean/RestoreBin`），保留 30 天，可单条还原；不直接 unlink |
| 白名单 | 用户可标记"永不扫描/永不清理"的目录（持久化，参考 Mole whitelist） |
| plist 备份 | 删 Preferences 前导出备份，卸载可整体撤销 |
| 系统保护区 | SIP 目录、`/System`、其他 app 的 Containers 数据、正在运行 app 的目录 —— 引擎层硬拒绝 |
| 占用检测 | 删除前 lsof/试探性打开检测，被占用则跳过并提示 |
| 操作日志 | 全量审计日志（时间、路径、大小、结果），支持"本次清理"回看 |
| 调研教训 | 绝不提供"一键全清"裸选项；每个模块都必须能"先看清单，再动手"（dry-run 即默认视图） |

---

## 5. 技术选型与架构

**决策：Swift 6 + SwiftUI，原生 macOS 14+，不跨端。**
理由：同类产品 Pearcleaner/MacSai/diskwise 均验证可行；文件扫描性能和系统集成（SMAppService、FSEvents、PhotoKit、QuickLook）原生最顺；Mole 的 Go 栈适合 CLI，GUI 产品不适合。

**分发**：Developer ID 签名 + 公证 + Homebrew Cask。**不上 Mac App Store**（沙盒无法全盘扫描、无法卸载其他 app —— CleanMyMac 也不在）。

**特权操作**：`SMAppService.daemon`（macOS 13+ 现代方案，替代 SMJobBless）+ XPC；仅 `/Library`、`/private/var` 等路径需要。Helper 校验同 Team 签名，只暴露白名单动作（move-to-trash / stat），不给任意文件删除。

**权限引导**：Full Disk Access（扫描 `~/Library` 与其他用户数据必需）+ Photos 权限，首启 guided flow。

```
mac-clear/
├── MacCleanApp/          # SwiftUI 壳 + 页面
├── Helper/               # SMAppService daemon（特权最小化）
├── Packages/
│   ├── ScannerKit        # 并发扫描引擎（actor），元数据枚举，FSEvents
│   ├── RuleKit           # 规则库加载/匹配/远程更新（JSON Schema）
│   ├── AgentRegistry     # AI 工具目录注册表（本设计的核心资产）
│   ├── UninstallKit      # 应用发现/指纹匹配/孤儿扫描/pkg receipts
│   ├── HashKit           # xxHash3 + 部分哈希；pHash/dHash 图像哈希
│   ├── RestoreKit        # 受管废纸篓 + 还原 + plist 备份
│   └── StorageKit        # GRDB/SQLite 扫描索引与历史
├── Rules/                # 内置规则 JSON（系统/浏览器/包管理器/AI）
├── cli/                  # 可选：Swift ArgumentParser CLI（macclean scan|clean）
└── docs/
```

**扫描引擎要点**：
- 全部 Scanner 为 `actor`，扇出并发遍历，进度流式回传（AsyncStream）到 UI；
- 只取 `URLResourceValues`（size/ dates/ bundle id），内容读取仅发生在哈希阶段；
- 扫描结果可缓存（SQLite），二次打开秒出，文件系统变更用 FSEvents 增量失效。

**UI 风格**：Pearcleaner 式左侧 Sidebar + 详情区；首页仪表盘 = 磁盘环形图 + 各模块"可回收空间"预估 + 一键进入；扫描过程实时滚动显示当前路径与累计大小。

---

## 6. 里程碑

| 阶段 | 内容 | 出口标准 |
|---|---|---|
| **M0** 骨架（1-2 周） | 项目结构、ScannerKit + RuleKit、系统垃圾基础规则、恢复站 v1 | 能扫能清，全走 Trash |
| **M1** 卸载（2-3 周） | 应用卸载全流程、残留匹配、孤儿扫描、FDA 权限引导、SMAppService helper | 卸载一个 app 残留清零，可撤销 |
| **M2** AI 模块（2 周） | AgentRegistry v1（全部工具路径）、大文件扫描 | 示例环境可回收 20G+ 的 AI 垃圾 |
| **M3** 去重与图片（3 周） | 重复文件三阶段、相似图聚类、照片图库接入 | Czkawka 级准确度 |
| **M4** 打磨（2 周） | 菜单栏常驻、Sentinel、CLI、规则远程更新、操作日志 UI、图标/官网 | 发布 v1.0 + Homebrew Cask |

---

## 7. 风险与对策

| 风险 | 对策 |
|---|---|
| 误删用户数据（最大信任风险） | 三级分类 + danger 锁 + 恢复站 30 天 + 白名单 + 审计日志，五重防护 |
| TCC 权限体验差 | 首启 guided flow，检测 FDA 状态自动引导系统设置 |
| AI 目录规则随工具迭代快速失效 | 规则外置 JSON 可热更；AgentRegistry 与代码分离 |
| Containers/Group Containers 属于沙盒应用敏感数据 | 默认 🔒，只对"已卸载应用"的残留开放 |
| iCloud/云盘占位文件被误算/误删 | 下载状态检测，占位文件不计大小、不可清理 |
| 公证/签名流程 | M0 就搭好 CI 公证流水线，不要最后补 |

---

## 附：示例扫描数据（用于校准规则优先级，数值为演示用例）

```
~/.cache              9.7G   （uv 4.9G / codex-runtimes 3.5G / puppeteer 502M / codebase-memory-mcp 438M）
~/Library/Containers  56G    （docker 55G / 腾讯会议 315M / 腾讯元宝 224M）
~/.npm                8.1G
~/.zcode              1.8G   （preinstalled-tools 1.6G）
~/.cursor             1.5G   （extensions 1.5G）
~/.codex              1.2G   （packages 587M / plugins 449M / thread_history sqlite 38M）
~/Library/Application Support/Cursor  3.5G
~/.claude / .gemini / .qwen / .continue   <20M
```

## 参考资料

- Mole: https://github.com/tw93/mole
- Pearcleaner: https://github.com/alienator88/pearcleaner
- Czkawka: https://github.com/qarmin/czkawka
- AI 工具磁盘占用指南: https://getcleanbit.app/guides/claude-code-cursor-codex-disk-space-mac 、https://clenzy.app/guides/clean-claude-code-ai-agent-cache-mac
- agent-cleanup: https://github.com/luchasarie/agent-cleanup
- PureMac: https://github.com/momenbasel/PureMac · MacSai: https://github.com/iliyami/MacSai · diskwise: https://github.com/DreamOfXM/diskwise
