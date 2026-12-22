# HANDOFF — 工作交接记录

> **约定**：每次工作结束前必须更新本文件，记录：正在做什么、完成了什么、卡在哪里、下一步计划、踩过哪些坑。
> 目的：任何会话（包括未来的 AI 助手）读完本文件即可无缝继续。

---

## 2026-12-22 · 会话 12（当前）

**正在做什么**：按用户两条硬性 UX 要求统一所有模块。

**已完成（本轮）**：
- **需求①：需要确认的默认不勾选**（`SafetyLevel.isDefaultSelected` 本就是仅 safe，修正两处违规）：
  - 重复文件：`smartSelect` 默认 `true`→`false`（重复项均为 review 级，默认不勾；用户可手动开「智能选择」或点「全选冗余」）。
  - 卸载残留：`selectedLeftoverIDs` 原「残留默认全选」→ 改为只勾 `safety == .safe`（review/danger 需用户确认）。
  - 系统清理/AI 缓存/大文件/图片本已合规（safe-only 或空）。
- **需求②：结果行点击弹出文件预览 + 在 Finder 中显示**（用户澄清：点击行应「弹出文件查看」，勾选走复选框）：
  - 新增可复用 `RowActionButton`（`ItemDetailSheet.swift`，folder/info 图标按钮）。
  - 所有扫描结果行：**点击行 → 文件用 Quick Look 预览（`quickLookPreview`），目录则弹详情面板**；行内「在 Finder 中显示」按钮（`FinderReveal.reveal`）+「查看详情」按钮（弹 `CleanItemDetailSheet`）；勾选走复选框。
    - 系统清理 `CleanItemRow`、大文件 `LargeFileRow`、重复文件 `PreviewFileRow`、图片 `SimilarImageCell`（缩略图点击预览）+ `ScreenshotRow`、AI 缓存 `AgentResultRow`、卸载残留 `LeftoverRow`（新抽）。
  - 各视图补 `import QuickLook`；复用已有 `FinderReveal.reveal`（路径不存在时降级父目录）。

**验证**：`swift build -c release` 通过；全量 **64 测试全绿**。

**下一步计划**：① 补测真实数据集二次扫描提速倍数；② 继续深挖现有功能（准确性/速度）。

---

## 2026-12-20 · 会话 11（当前）

**正在做什么**：继续深挖现有功能（准确性/深度）。

**已完成（本轮）**：
- **重复检测保留建议多维评分**（`DuplicateService.keepScore`）：原逻辑只按"不在废纸篓 + 修改时间最早"保留，容易把真正的文件删掉、留下临时副本。改为三维评分排序：
  1. **位置优先级**：文档(6) > 图片/影片/音乐(5) > 主目录其他(4) > 桌面(3) > 下载(2) > 缓存/临时(1) > 废纸篓(0) —— 临时/下载副本优先删，真正的文件优先留；
  2. **路径越短越好**（少嵌套更像主文件）；
  3. **修改时间越早越好**（原始文件）。
- **测试**：新增 `DuplicateServiceTests`（位置优先级/路径深度/时间 3 个），全量 **58 测试全绿**。
- **卸载残留检测准确性：短 token 过滤**（`InstalledApp.matchTokens`）：原逻辑把可执行名/显示名全部作为 token，短 token（如 "app"/"go"/"ai"）区分度低，`.loose` 模式"包含任意 token"会误匹配大量无关文件（如 "app" 命中 "AppleSomething"）。改为只保留长度 ≥4 的 token（bundle ID 始终保留，最具区分度）。新增 `短 token 过滤` 测试。
- **测试**：新增 `DuplicateServiceTests`（3 个）+ `短 token 过滤`（1 个），全量 **59 测试全绿**。
- **速度：目录体积缓存 `VolumeCache`**（ScannerKit/VolumeCache.swift）：缓存「目录→(mtime,总字节,文件数)」到 `AppSupport/VolumeCache/volume_cache.json`；`DirectorySizer.measure` 命中 mtime 未变的目录直接复用总大小、跳过递归遍历（静止目录 O(1)）；24h 过期 + 1 万条淘汰 + 损坏重建；`measureAll` 起止 load/save。`DirectorySizer` 被卸载/AI缓存/系统清理共用，重复扫描提速明显。`AppDirectories` 新增 `volumeCache` 目录。新增 `VolumeCacheTests`（存取命中/mtime 失效/持久化 3 个）。
- **测试**：新增 `DuplicateServiceTests`（3 个）+ `短 token 过滤`（1 个）+ `VolumeCacheTests`（3 个），全量 **62 测试全绿**。
- **速度：AI 缓存扫描改用缓存遍历**（`AgentScanner.resolveTargets` 改 async）：`ageFiltered`/`modelWeights` 模式原用扁平 `FileManager.enumerator`（无缓存），重复扫描重遍历；改用缓存的 `DirectoryScanner`（`useCache: true`），重复扫描走 ScanIndexCache 短路。行为不变（同样收集文件）。
- **准确性/深度：相似图像素级复核**（HashKit/ImageHasher.swift）：新增 `ImageSignature`（16×16 灰度，256 字节）+ `meanAbsoluteDifference`；`ImageHasher.analyze(of:)` 一次解码同时算双哈希+签名（避免两次解码）。`ImageCleanupService` 聚类加第三道关：dHash≤8 且 aHash≤6 且**像素平均绝对差≤8**（有签名时）才判定相似；缓存命中无签名则跳过此关。新增 `像素签名平均绝对差`/`签名维度正确` 测试。
- **测试**：新增 `DuplicateServiceTests`（3 个）+ `短 token 过滤`（1 个）+ `VolumeCacheTests`（3 个）+ 像素签名（2 个），全量 **64 测试全绿**。
- **验证**：`swift build -c release` 通过。

**下一步计划**：① 空间分析增量扫描（只重扫变更目录，进一步提速）；② 相似图像素级复核（更极致准确性，IO 代价高）；③ 补测真实数据集二次扫描提速倍数。

---

## 2026-12-19 · 会话 10（当前）

**正在做什么**：按用户方向调整——**不扩功能，深挖现有功能**（深度/准确性/速度）。

**已完成（本轮）**：
- **相似图准确性：aHash 双哈希**（HashKit/ImageHasher.swift）：一次缩放同时算 dHash（梯度）+ aHash（均值），聚类要求**两者都 ≤ 阈值**（dHash≤8 且 aHash≤6）才判定相似，显著降低 dHash 单独的误判（不同图但梯度相似）。`PerceptualHash` 结构 + `encoded()`/`parse()` 编解码（放 HashKit，测试可直接用）。
- **相似图速度：感知哈希缓存**：复用 `SharedHashCache`，路径→(mtime,size,"dHash:aHash") 持久化；重复扫描跳过解码未变更图片。
- **重复检测准确性：逐字节终验**（fdupes 的 cmp 阶段）：`FileHasher.areByteIdentical`（先比大小短路，再分块逐字节比较）；`DuplicateService` 全量哈希命中后，对组内文件与首个逐字节确认（<32MB 才逐字节，超大文件信任 SHA256 以平衡 IO）。
- **规则引擎准确性：大小上限**（`CleanupRule.maxSizeBytes`）：跳过超过上限的文件（防误删超大文件被误判为缓存）；`crash-reports` 规则设 50MB 上限；RuleEvaluator 加检查。
- **测试**：新增 6 个（逐字节比较 3 个、感知哈希 v2 2 个、规则大小上限 1 个），全量 **55 测试全绿**。
- **验证**：`swift build -c release` 通过。

**下一步计划**：① 继续深挖速度（如重复检测的预哈希并行度、空间分析的增量扫描）；② 深度（如相似图加像素级复核、重复检测的保留建议优化）；③ 补测真实数据集二次扫描提速倍数。

---

## 2026-12-19 · 会话 9（当前）

**正在做什么**：重复文件结果页大改版（参照柠檬截图，CleanUp 风格）。

**已完成（本轮）**：
- **重写 `DuplicatesView`**：顶部大数字统计（可释放空间 30pt + 已选文件数/体积 + 重复组数）+ 智能选择开关（自动勾选每组冗余副本，可关）；分类 tabs（全部/音频/视频/文档/图片/压缩包/其他，带组数徽标，按扩展名归类）；**左组列表**（图标/组名/共 N 项/单文件大小/可释放/已选体积，选中高亮）+ **右侧预览面板**（组头 + 文件清单，图片用 `ImageThumb` 缩略图，非图片用 doc 图标；每行复选 + 建议保留徽章 + 路径/大小/日期）；点击行弹 `CleanItemDetailSheet`。
- **视图模型扩展**：`DuplicateCategory` 枚举（按扩展名归类）、`selectedCategory`/`selectedGroupID`/`smartSelect` 状态、`filteredGroups`/`selectedGroup`/`groupCount(in:)`/`selectedBytes(in:)`/`icon(for:)`、`setSmartSelect`/`selectAll(in:)`；扫描后默认选中第一个组。
- **验证**：`swift build -c release` 通过；`dist/MacClean.app` 已重打包。

**下一步计划**：① 图片清理页对齐设计稿②（顶部说明条 + 发现可清理胶囊）；② 隐私与权限模块；③ 碎纸机模块；④ 空间分析 treemap 可视化。

---

## 2026-12-19 · 会话 8（当前）

**正在做什么**：按用户要求「搜竞品机制/算法 → 优化自己」——调研开源/商业工具的算法，落地可优化项。

**调研结论（来自 Czkawka 源码 `czkawka_core/src/tools/duplicate/core.rs` + `common/mod.rs`，已核对）**：
- 重复文件三阶段：按大小分组 → 预哈希（读首+尾各 **4KB**，`PREHASHING_BUFFER_SIZE=4*1024`，文件≤8KB 整读）用 **xxh3** → 全量哈希用 **blake3**；预哈希结果**持久化缓存**（`use_prehash_cache`），只对 >1 的组做全量哈希；预筛顺序 大小→(可选)名称/扩展名→预哈希→全量哈希。
- 相似图：dHash + 汉明距离（与本项目一致）。
- 对比 fdupes/rdfind：size→partial hash→full hash→**逐字节比较**（防碰撞）。

**已完成（本轮）**：
- **预哈希采样 64KB→4KB**（`FileHasher.sampleBlockSize`，对齐 Czkawka `PREHASHING_BUFFER_SIZE`）：预筛阶段 IO 降到 1/16（旧版首尾 128KB/文件 → 现 8KB/文件），正确性由全量 SHA256 兜底。这是重复扫描的主要提速点。
- **哈希缓存 `HashCache`**（HashKit/HashCache.swift，对齐 Czkawka `use_prehash_cache`）：路径→(mtime,size,hash) 持久化到 `AppSupport/HashCache/hash_cache.json`；mtime/size 未变直接复用哈希、跳过读文件；24h 过期 + 2 万条容量淘汰 + 损坏重建；NSLock 并发安全。接入 `DuplicateService.hashGroup`（预哈希与全量哈希两阶段都查/存缓存），扫描起止 load/save。`AppDirectories` 新增 `hashCache` 目录。
- **规则库 17→27 条**（`builtin_rules.json`）：新增 Firefox/Safari/Brave 缓存、CocoaPods/SwiftPM/Cargo/Maven 缓存、Docker 日志、Xcode 模拟器设备数据、iOS 设备备份。按安全等级分级（safe 22 / review 5），大项（Maven/模拟器/备份）标 review 且设 30 天年龄阈值。
- **验证**：`swift build -c release` 通过；全量 **49 测试全绿**（新增 HashCache 4 个：存取命中/mtime+size 失效/持久化跨实例/容量淘汰）。

**未做（评估后放弃/待办）**：
- 快速哈希（xxhash64/blake3 纯 Swift 实现）：CryptoKit SHA256 在 Apple Silicon 有硬件加速，且全量哈希只在预筛幸存者（少数真重复）上跑，收益有限；且纯 Swift 实现有正确性风险。暂保留 SHA256。
- 相似图 O(n²) 聚类改 MIH/LSH：64 位 dHash + 阈值 8 无法用 MIH 保证召回（需 >8 分块，64 位不够），会漏检；典型图集（<1 万）O(n²) 仅数十毫秒，暂不改。

**下一步计划**：① 如需进一步提速重复扫描，可加预哈希缓存（path→hash，按 mtime 失效）；② 继续 CleanUp 对标待办（重复文件页改版/图片页设计稿②/隐私权限/碎纸机）；③ 补测真实数据集二次扫描提速倍数。

---

## 2026-12-12 · 会话 7（当前）

**正在做什么**：落地 CleanUp 对标头号项「一键全扫描 + 三步动线」（概览页一个入口，串起多模块，汇总成报告）。

**已完成（本轮）**：
- **`FullScanView.swift`**（MacCleanApp/Views/）：`FullScanState`（@Observable）并发跑「系统垃圾 + AI 缓存 + 大文件」三个扫描（`async let` 三路并发，共享 `RestoreBin`，进度回调切主线程滚动），聚合出可立即回收（系统+AI）与大文件清单；`FullScanReportView`（sheet，CleanUp 风格）——顶部大数字「可立即回收」+ 三个分模块统计卡片（系统垃圾/AI缓存/大文件，可点击跳转对应模块清理）+ 大文件 Top5 + 底部「完成」。**报告只读不清理**（避免跨模块清理的复杂与风险，清理在各模块进行）。
- **首页入口**：MainView 首页头部（设置齿轮左侧）加「一键扫描」渐变按钮（`wand.and.stars`）→ 打开报告 sheet 并立即 `fullScan.run(restoreBin:)`。跳转清理时关闭 sheet 并 `appViewModel.page = 目标模块`。
- **验证**：`swift build -c release` 通过；`dist/MacClean.app` 已重打包。

---

## 2026-12-11 · 会话 6（当前）

**正在做什么**：落地「扫描结果索引缓存」（HANDOFF 会话 4 第 9 条已定稿设计）——解决用户明确要求的"每次重复全盘扫描很慢"。动机：本轮空间分析 CLI 实测默认 6 目录冷扫 **629 秒**，重复扫描浪费明显。

**已完成（本轮）**：
- **`ScanIndexCache`**（ScannerKit/ScanIndexCache.swift）：单 JSON 持久化到 `AppDirectories.scanIndex/scan_index.json`（`AppDirectories` 新增该目录常量 + ensureCreated）。键=目录绝对路径，值=`CachedDirectory{path, mtime, children:[CachedChild{path,mtime,size,isDirectory}], cachedAt}`。API：`load()/save()`（原子写）、`childEntries(of:currentMtime:)`（mtime 命中且未过期→返回子项短路；否则 nil）、`store(directory:mtime:children:)`、`clear()`、`directoryCount`。容量限制 2000 目录/2 万条目（`evictIfNeededLocked` 按 cachedAt 旧→新淘汰）+ 24h 过期 + JSON 损坏整体重建。NSLock 保护（并发扫描安全）。测试可注入临时 fileURL。
- **`DirectoryScanner` 改逐目录递归 + 缓存集成**：由单个扁平 `FileManager.enumerator` 改为 `contentsOfDirectory` 逐目录递归（缓存短路需按目录粒度）。进入目录先查缓存——mtime 命中→直接产出缓存子项并对子目录递归（可继续命中，静止子树 O(1)）；未命中→枚举 + 写缓存。`dirMtime` 函数顶部取一次、查/存共用（每目录系统调用减半）。新增 `useCache: Bool` 便捷构造（用进程级 `SharedScanIndexCache.shared`）与 `indexCache:` 注入；默认关闭（`indexCache=nil`，纯遍历不缓存）。
- **行为契约保持（关键）**：旧枚举器**不产出根目录本身**，故根目录不计入 `pathsScanned`（已踩坑，见下）。全量发现/minFileSize 过滤/includeDirectories/进度心跳/协作取消/跳过符号链接/iCloud 占位标记 全部保持；保留 a3d2e54 的"不做保护区拒绝"。
- **4 个扫描服务开启缓存**：`LargeFileService`/`SpaceAnalysisService`/`DuplicateService`/`ImageCleanupService` 构造扫描器时加 `useCache: true`，跨服务共享同一份索引。
- **测试**：新增 `ScanIndexCacheTests`（存取命中/mtime 变化失效/持久化跨实例命中/容量淘汰最旧，4 个全绿）；快速扫描测试（全量文件发现/大小阈值过滤/目录输出开关/进度心跳/目录测量/并发测量）6 个全绿——重构无回归。

**踩坑（重要）**：
1. **`FileManager.enumerator` 不产出根目录本身**——旧引擎 `pathsScanned` 不含根。我起初在根目录分支多 `pathsScanned += 1`，导致 `全量文件发现` 期望 3 实得 4 失败。修复：根目录只递归、不计数。
2. **`swift test --filter` 匹配的是函数/套件标识符，不是中文显示名**——`--filter "保护区根拒绝"` 匹配不到（0 tests）；要用 `--filter "ScanIndexCacheTests"` 或函数名 `scanFindsAllFiles`。
3. **过期测试 `保护区根拒绝`（扫描 /System）现在极慢**：旧扁平枚举器整树只 opendir 一次（~57s）；改逐目录 `contentsOfDirectory` 后对 /System 这种"目录多而小"的树开销放大（>300s）。这是冷路径固有代价，真实主目录（目录少而大）受影响小（实测见下）。该测试本身仍因 a3d2e54 断言失效，与本轮无关。
4. **`ScanIndexCache` 的 `load()` 会清空未持久化的内存条目**：扫描器 `run()` 开头调 `load()` 从磁盘重载，若调用方只在内存 `store()` 而没 `save()`，条目会被 `load()` 清掉、短路不触发（写短路测试时踩到）。跨扫描复用靠磁盘：每次扫描末尾 `save()`，下次开头 `load()`。

**冷/热扫描实测说明**：默认 6 目录全量数据集（基线 629 秒）的二次扫描提速数字**未能在本次会话可靠测得**——5~10 分钟的后台任务在本环境反复被回收（冷扫日志只剩标题、缓存未落盘）。改用**确定性端到端测试**证明短路有效：`缓存短路产出幽灵文件`——在缓存里放一个磁盘上不存在的 ghost.txt，带缓存扫描器仍产出它（磁盘上无此文件，只有走缓存短路才可能），5/5 缓存测试全绿。机制已被确定性验证；真实数据集的提速倍数留待下次在能长时间运行的环境补测（跑两次 `macclean space` 对比耗时即可）。

**性能优化（本轮关键）**：`walkDirectory` 由 `async` 改为**同步递归**——它内部只有同步调用（`continuation.yield`/缓存读写/`contentsOfDirectory`/自递归），标 `async` 会让每次递归成潜在挂起点，深树开销放大（旧 async 版冷扫 10:53 CPU 仍未完成、明显慢于 629s 基线；同步版应回落到基线水平）。另将目录 mtime 改为函数顶部取一次、查/存共用（每目录系统调用减半）。

**下一步计划**：① 在能长时间运行的环境补测真实数据集二次扫描提速（两次 `macclean space` 对比）；② 继续 CleanUp 对标待办（一键全扫描动线/重复文件页改版/图片页设计稿②/隐私权限/碎纸机）。

**补充（同轮收尾）**：已删除过期测试 `保护区根拒绝`（断言 a3d2e54 移除的"扫描器拒绝保护区根"旧行为，且扫 /System 拖慢整套）——保护区硬约束下沉到删除层 `ProtectedPaths`，已由 `MacCleanCoreTests/ProtectedPathsTests` 充分覆盖（前缀/Homebrew/保护节点/主目录/特权）。**全量 45 测试现全绿、0.067 秒跑完**（移除慢测试后整套飞快）。

---

## 2026-12-11 · 会话 5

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
