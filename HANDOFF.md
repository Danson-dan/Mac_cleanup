# HANDOFF — 工作交接记录

> **约定**：每次工作结束前必须更新本文件，记录：正在做什么、完成了什么、卡在哪里、下一步计划、踩过哪些坑。
> 目的：任何会话（包括未来的 AI 助手）读完本文件即可无缝继续。

---

## 2026-12-11 · 会话 5（当前）

**正在做什么**：按 CleanUp 风格改造界面 —— 落地 CleanUp 招牌但 MacClean 缺失的**空间分析模块**（竞品对标清单第 2 条：磁盘占用可视化，从总览钻取到文件详情）。

**已完成（本轮）**：
- **服务层 `SpaceAnalysisService`**（MacCleanServices/SpaceAnalysisService.swift）：复用 `ScannerKit.DirectoryScanner`（元数据级、`includeDirectories: true`），把流式 `FileRecord` 按「父路径 -> 子节点」字典增量建树，后序遍历自底向上累加体积；同一遍按扩展名聚合出 8 类占比（视频/音频/图片/文档/压缩包/开发/应用/其他）。`SpaceNode.categoryStats()` 与 `SpaceAnalysisResult.categoryStats` 双入口。进度每 400 条节流回传。多根目录（ScopePicker）聚合为一份结果。磁盘已用/总容量取自 `DiskOverviewService.load()`。
- **视图 `SpaceAnalysisView`**（MacCleanApp/Views/SpaceAnalysisView.swift）：CleanUp 风格——顶部大数字（磁盘已用 30pt + 可用/总容量 + 扫描范围可见 + 遍历路径数）+ 磁盘用量条 + 分类占比堆叠条 + 三列图例；下方面包屑钻取列表（根目录/逐级返回 + 子项按体积降序 + 占比迷你条 + 百分比 + 体积），目录行可下钻、文件行为叶子。idle（中央开始分析）/scanning（ScanningView）/ready 三态与其它页一致；遵守"进入不自动扫描"硬约束；只读分析不提供清理动作。`SpaceNodeRow`/`FlowLegend` 子组件。
- **接入导航**：`Page` 枚举新增 `spaceAnalysis = "空间分析"`（icon `chart.pie.fill`、subtitle「磁盘占用可视化与钻取」，排在 largeFiles 后）；`Theme.tint` 配色 0x60A5FA；`MainView` 路由 `case .spaceAnalysis: SpaceAnalysisView()`。
- **CLI `macclean space`**：对标已有 `large`，输出磁盘已用/可见体积/耗时 + 按类型占比条形 + 各顶层目录体积，便于脚本化快速定位占空间目录。
- **验证**：`swift build -c release` 通过（仅 DuplicateService/SystemMonitorService 既有告警，非本轮代码）。

**踩坑/注意**：
- `ProgressCounter` 是 `final class`（需 label/total/increment()），不是无参计数器——空间分析里改用简单 `sinceProgress` 取模节流，不要误用。
- **过期测试 `保护区根拒绝`**（ScannerKitTests）当前失败：它断言"扫描保护区根目录应产出空结果"，但这是 commit a3d2e54 之前的老断言——a3d2e54 正是**有意移除**了扫描器的保护区拒绝逻辑（主目录被误拒导致大文件/重复/图片扫描从未执行）。**本轮改动只加了 5 行接入代码 + 2 个新文件，没碰 ScannerKit/DirectoryScanner/ProtectedPaths，此失败与本轮无关**。待办：更新该测试断言为"保护区根会被正常扫描（删除层才有保护区硬保护）"，注意它会真实遍历主目录较慢（曾跑 57s），建议改用小型临时受保护路径或 mock。

**下一步计划**：其余 CleanUp 对标项（按优先级）——① 一键全扫描 + 三步动线（概览页入口，串系统清理+AI缓存+大文件，汇总报告）；② 重复文件结果页大改版（柠檬截图：大数字统计/分类 tabs/左组右预览/智能选择）；③ 图片清理页对齐设计稿②（顶部说明条+发现可清理胶囊）；④ 隐私与权限模块；⑤ 碎纸机模块（与恢复站形成可还原/不可还原双模式）。

---

## 2026-11-29 · 会话 4（当前）

**正在做什么**：按用户反馈迭代 —— ① 全局 Clear→Clean 改名；② 取消自动扫描；③ 扫描进度表 + 路径滚动；④ 图标调整。

**已完成（本轮）**：
- **大文件页表格化（参照设计稿③）**：顶部六边形统计头（发现数量/可释放空间）+ 分类筛选 chips + 阈值菜单；表格行加类型图标/建议清理徽章（≥1GB）/操作列；底部重新扫描 + 渐变「清理选中项」CTA
- **ScanningView 升级（参照设计稿①）**：旋转六边形进度徽标 + bullet 状态行 + 最新行蓝底高亮胶囊
- **卸载页重构（用户反馈）**：选中应用即自动扫描该应用残留并清空上一应用列表（修复滞留 bug，快速切换时丢弃过期结果）；清单改为"应用本体（必选）+ 残留文件"一体化勾选；残留行支持点击详情
- **卸载默认态调整（用户反馈）**：应用本体默认不勾选（勾选才卸载应用，不勾选=仅清理残留，UninstallService 支持 includeBundle 参数），残留项默认全选，按钮文案随勾选动态变化
- **底部 CTA 统一**：新增 BottomActionBar 组件（重新扫描 + 渐变清理选中项），挂载到系统清理/AI 缓存/重复文件/大文件四页，移除 header 重复按钮
- **扫描入口优化（用户反馈）**：header 的开始扫描按钮移除（避免双入口），底部按钮 idle 态显示「开始扫描」；大文件页 idle 中央加渐变开始扫描按钮；重复文件收集阶段转发扫描进度（progress 事件实时滚动，不再像卡死）
- **布局微调（用户反馈）**：左侧品牌栏「开始扫描」CTA 移除（改版本标语）；header「开始扫描」按钮恢复；窗口高度 680→620；设置改为首页右上角齿轮按钮（网格去掉设置卡片）；新增「启动项管理」模块（恢复站前）：扫描用户域/系统域 LaunchAgents/LaunchDaemons，移除入恢复区（系统域提权）
- **启动项管理表格化（参照设计稿）**：按应用聚合（图标+名称）+ 状态徽章（全部开启/部分开启/全部关闭）+ 组级开关（写 plist Disabled 字段，系统域提权 PlistBuddy）+ 开机自启项计数 + 展开箭头；展开显示单项（域徽章/Label/Finder/移除入恢复区）；顶部搜索框；开关重启后生效提示。新增 PrivilegedMover.runAdminCommand
- **首页系统信息条（用户需求）**：SystemMonitorService（CPU tick 差值/host_statistics64 内存/SMC 私有接口读温度与风扇，多 key 尝试不可用降级 "--"）+ SystemStatsStrip 组件（TimelineView 2 秒刷新，温度>80 红 >65 橙），挂载首页右上角
- **扫描范围选择（用户需求）**：ScanScopes（默认 6 目录 + 自定义目录持久化）+ ScopePicker 组件，重复文件/图片管理页可勾选范围与添加目录，扫描传参 roots；图片服务 roots 参数化
- **性能优化（用户需求）**：扫描/哈希任务降级 .utility 优先级（不抢占 UI CPU），图片页收集加进度心跳
- **监控修正（用户需求）**：温度改 CPU 传感器 key（Tp01/Tp09/TC0P/TC0D/TC0E），风扇仅 F0Ac（CPU 风扇）
- **品牌视觉重设计（用户需求）**：渐变填充六边形 + 扫帚 + 虚线轨道 + 呼吸光晕动画；slogan 改「轻装上阵，焕然一新 / AI 缓存 · 系统垃圾 · 应用残留，一次清干净」
- **SMC 深坑（进行中）**：selector=1 是唯一合法调用（kr=0）但输入布局仍错位（#KEY 读不到、索引枚举返回空 key）；selector 2-5 kr=BadArgument。诊断代码与 selector 扫描已留在 SMCReader（diagnose 方法）。下一步：逐字节对齐开源实现（参考 exelothme/Stats 的 SMC.swift，MIT 协议），重点核对 Swift struct 内存布局与官方 smc.c 的差异（bytes tuple vs 数组、对齐填充）
- **SMC 根因确认（重要）**：selector=2 返回 kIOReturnNotPrivileged(0xE00002C2) —— Apple Silicon 上 SMC 温度/风扇读取需要特权（柠檬有特权 helper 所以能读）；selector=1 是无害空操作。UI 已降级为 thermalState 文案（正常/偏高/很热/过热）。**v0.4 方案**：SMAppService 特权 helper 内做 SMC 读取，一次解决提权与 SMC 两件事
- **本轮 UI**：启动项展开条目加齿轮文档图标；BottomActionBar 两按钮改等宽充满（maxWidth infinity + 高 46pt）
- **踩坑**：全局改名把 MacClearError→MacCleanError，新写代码引用旧名报 cannot find（改名后新代码要用新类型名）
- 待办（下一轮）：图片清理页对齐设计稿②（顶部说明条+发现可清理胶囊）、系统清理/重复文件页底部渐变 CTA 统一
- **条目详情**：扫描结果点击任意行弹出详情面板（完整路径可复制/大小/类型/修改时间/安全等级/备注），支持「在 Finder 中显示」（不存在时降级父目录）与「用默认应用打开」；已接入系统清理/大文件/重复文件行，AI 缓存与恢复区行内加 Finder 定位按钮
- **文档去个人化**：所有 .md 的"本机实测"表述改为"示例数据（演示用例）"，移除个人机器信息（路径均通用 ~/ 形式）
- **UI 重构（参照用户设计稿）**：左侧 300pt 渐变品牌栏（logo/轻量清理/六边形主视觉/slogan/开始扫描 CTA）+ 右侧深空背景双列玻璃卡片网格（8 模块）；二级页统一 PageHeader（返回+标题）；全局暗色 preferredColorScheme(.dark)；Theme.swift 色板（bg 0x0B1220/面板渐变/青蓝 CTA/玻璃卡片）；卸载页 NavigationSplitView→自定义 HStack+内嵌搜索框；删除 DashboardView（首页网格替代）
- **应用图标**：用户设计稿 PNG → 探测发现棋盘格烙进像素(a=255) → Swift 脚本圆角蒙版裁切(内缩4.5%/圆角23%) → iconset 全尺寸 → iconutil 合成 AppIcon.icns → make_app.sh 装入 Contents/Resources + CFBundleIconFile
- **改名**：MacClear→MacClean 全量替换（包名/模块目录/CLI `macclean`/bundle id `com.danson.macclean`/日志子系统/UserDefaults 键/AppSupport 路径/README/HANDOFF/打包产物 dist/MacClean.app）
- **取消自动扫描**：系统清理/AI 缓存/重复文件/图片管理 4 页移除进入自动扫描与 scanIfNeeded；卸载页选中应用不再自动扫残留，改为显式"扫描残留"按钮
- **扫描进度体验**：新增 ScanningView 组件（进度指示 + 终端风格滚动状态行，保留最近 8 条）；RuleEvaluator/AgentScanner/DirectorySizer/SystemClean/LargeFile/Duplicate（三阶段含计数器 ProgressCounter）/ImageCleanup 全链路 onProgress 回调
- **图标**：概览=house.fill 主页图标；大文件=doc 图标叠加 Big 字样（自定义 PageIcon）

## 2026-11-29 · 会话 3（历史）

**正在做什么**：v0.1.0 全量开发收官（M0→M4 全部完成）。

**已完成**：
- **M0 核心层**：MacCleanCore（模型/安全等级/保护区/中文日志）、RestoreKit（受管废纸篓）、RuleKit（17 条内置规则 JSON 引擎）、ScannerKit（元数据扫描）
- **M1 卸载**：UninstallKit（应用发现 + 20 位置残留匹配三策略）、卸载全流程（优雅退出→plist 备份→入恢复区→系统域提权）、卸载 UI
- **M2 AI 模块（核心差异化）**：AgentRegistryKit（15 个 AI 工具注册表、5 种清理模式）、AI 缓存页、大文件页；CLI `ai` 真机实测 11 条规则命中 3.3GB
- **M3 去重与图片**：HashKit（部分指纹/全量 SHA256/dHash）、重复文件三阶段管线、相似图聚类、截图清理、双页面 UI
- **M4 打磨**：菜单栏常驻（磁盘余量 + 一键快速清理）、release 打包（`Scripts/make_app.sh`，ad-hoc 签名）
- **测试**：40 个 Swift Testing 单元测试全绿
- **文档**：README/CHANGELOG/HANDOFF 同步至交付状态
- 应用已在开发机运行（dist/MacClean.app，release 构建）

**卡在哪里**：
- （已解决 2026-11-29）GitHub SSH 公钥已绑定，remote 已切 git.com:Danson-dan/Mac_cleanup.git，v0.2.0 及全部历史已推送

**下一步计划**（v0.2 方向）：

## 竞品对标：CleanUp（aodo365）功能借鉴（2026-12-11 学习）
来源：https://www.aodo365.com/cleanup.html（9 大模块：智能扫描/应用卸载/空间分析/登录项与扩展/大文件/重复文件/重复图片/隐私与权限/碎纸机）
可借鉴设计点（下轮排期）：
1. **一键全扫描**：CleanUp 强调一次扫描覆盖全部模块；MacClean 可在概览页加「一键扫描」入口，依次跑系统清理+AI 缓存+大文件，汇总成一份报告
2. **空间分析模块**（MacClean 缺失）：磁盘使用可视化（从总览到文件详情），独立成页；可复用 DirectoryScanner + 分类聚合
3. **隐私与权限模块**（MacClean 缺失）：App 权限管理、浏览器历史/Cookie、最近项、Wi-Fi 记录清理——安全敏感，需 danger 级确认
4. **碎纸机模块**（MacClean 缺失）：安全擦除（覆写后删）、强制删除锁定文件——与恢复站形成「可还原 vs 不可还原」双模式
5. **界面节奏**：CleanUp 主打「一次扫描→识别冗余→清理」三步流，MacClean 可把首页 CTA 与各模块扫描按钮串成同一动线

## v0.5 特权 Helper 设计草案（2026-11-29 定稿，下轮照此开工）

1. **前置工作**：SMAppService 要求 helper 内嵌于 .app bundle——纯 SwiftPM 装不进，需先迁移 XcodeGen/xcodeproj（make_app.sh 组装主 app 时用 SMAppService.register）；本地 ad-hoc 签名下 register 可能失败，代码保留 osascript 降级路径
2. **新 helper target**：SMCHelperDaemon（bundle id `com.danson.macclean.helper`）
3. **XPC 协议**（NSXPCConnection）：`readSMC(key) -> Double`、`readTemperature/readFan`（SystemMonitorService 的 SMC 枚举逻辑整体迁移进 helper，参考 Stats MIT 版 SMC.swift 逐字节对齐布局）、`moveToTrash(paths)`（替代 PrivilegedMover 的 osascript 弹窗）、`setLaunchItemPlist(path, disabled)`
4. **主 app 侧**：SystemMonitorService 改经 XPC 调 helper，温度/风扇恢复真实数值
5. **安装引导**：设置页「安装辅助工具」按钮 → SMAppService.daemon.register → 状态展示（未安装/已安装/需更新）；卸载 unregister
6. 顺带任务：GitHub Actions CI（build+test）、AI 规则 JSON 热更新、照片图库 PhotoKit
7. 手动维护任务：handoff 文档、README/CHANGELOG 同步
8. **权限引导（用户需求）**：检测完全磁盘访问状态（尝试读受保护文件探测），未授权时显示引导卡片（跳转系统设置 → 隐私与安全性 → 完全磁盘访问权限），列出需要 FDA 的功能清单
9. **扫描结果索引缓存（用户需求，重要）**：避免每次重复全盘扫描——
   a) 扫描完成时把「目录快照」写入索引（JSON/SQLite：路径、子项 mtime+size 摘要、扫描时间）
   b) 下次扫描：目录 mtime 未变 → 直接复用上次该子树的记录（短路）；变了 → 只重扫该子树
   c) 失效策略：FSEvents 监听范围内目录变更（增量失效），或简单按 24h 过期
   d) 实现位置：ScannerKit 新增 ScanIndexCache（JSON 文件存 ~/Library/Application Support/MacClean/ScanIndex/）
   **实现设计（下轮直接照做）**：
   - 数据结构：`CachedDir { path, mtime, children: [[path, mtime, size]] }`，缓存键=目录绝对路径，值=该目录直接子项清单（含子目录 mtime 指纹）
   - ScanIndexCache API：`load()/save()`（JSON 单文件）、`childEntries(of: URL, currentMtime: Date) -> [FileRecord]?`（mtime 命中→返回子项；否则 nil）
   - 集成点：DirectoryScanner.run() 枚举前查缓存——mtime 命中→直接 yield 子项并对每个子目录递归（子目录 mtime 未变→继续短路，静止子树 O(1)）；未命中→枚举并 store
   - 容量限制：单 JSON 最多 2000 目录/2 万条目，超出淘汰最旧
   - 失效：目录 mtime 变化即失效；JSON 文件损坏则整体重建
10. **重复文件结果页大改版（参照柠檬截图，用户需求）**：顶部大数字统计（总重复体积/已勾选统计）+ 分类 tabs（全部/音频/视频/文档/图片/其他）+ 左侧组列表（组名/共 N 项/已选 X MB）+ 右侧预览面板（图片视频缩略图）+ 智能选择开关 + 预览模式开关 + 返回/立即清理底部栏
11. **大文件页已接 ScopePicker（本轮完成）**：默认 6 目录，不再全盘扫描


（历史计划备份）1. 推送代码后补 CI；2. SMAppService 特权 helper；3. AI 规则热更新/PhotoKit；4. 签名公证与 Homebrew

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
- 示例扫描数据（演示用例）：~/.cache 9.7G（uv 4.9G/codex-runtimes 3.5G）、npm 8.1G、Docker 55G、codex 1.2G、cursor 1.5G、zcode 1.8G
