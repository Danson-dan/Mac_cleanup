# HANDOFF — 工作交接记录

> **约定**：每次工作结束前必须更新本文件，记录：正在做什么、完成了什么、卡在哪里、下一步计划、踩过哪些坑。
> 目的：任何会话（包括未来的 AI 助手）读完本文件即可无缝继续。

---

## 2026-11-29 · 会话 1

**正在做什么**：项目立项 → 全网调研 → 产品/技术设计 → 仓库初始化。

**已完成**：
- 竞品调研：Mole（76.5k★ Go CLI）、Pearcleaner（15.2k★ Swift/SwiftUI，已停更）、Czkawka/dupeGuru（去重与相似图算法参考）、AppCleaner。结论：**没有竞品系统化覆盖 AI Agent 目录**，这是差异化核心
- 本机实测（为规则优先级提供数据）：`~/.cache` 9.7G（uv 4.9G、codex-runtimes 3.5G）、`~/.npm` 8.1G、Docker 容器 55G、`~/.cursor` 1.5G、`~/.codex` 1.2G、`~/.zcode` 1.8G
- `DESIGN.md` v0.1：8 模块设计、AI 缓存模块规则表、三级安全分类、卸载指纹匹配算法、Swift 6 + SwiftUI 技术栈、M0-M4 里程碑
- 仓库接入 GitHub：`Danson-dan/Mac_cleanup`（GPL-3.0），同步远端历史，补 `.gitignore`
- `README.md`、`CHANGELOG.md`、本文件

**卡在哪里**：
- **GitHub 推送无凭证**：环境无 `gh` CLI、无 SSH key，HTTPS 推送报 `could not read Username`。提交 `d8c4a37`（DESIGN.md）已本地完成，本次提交同样待推送，需用户手动 `git push` 或配置凭证后由 AI 推送

**下一步计划**（M0 · 项目骨架）：
1. Xcode 项目骨架：SwiftUI App 壳 + SPM 多模块（ScannerKit / RuleKit / RestoreKit）
2. ScannerKit：actor 并发扫描引擎，元数据枚举（URLResourceValues，不读内容），进度 AsyncStream
3. RuleKit：规则 JSON 加载/匹配，内置系统垃圾基础规则（缓存/日志/废纸篓/Xcode/npm）
4. RestoreKit：受管废纸篓（删除→移入→30 天保留→还原）
5. 代码规范执行（见踩坑下方"规范速查"）

**规范速查**（所有代码必须遵守）：
- 注释全部中文；变量/函数名语义化英文；风格简洁、现代、规范、高可读
- 文件头：`@Author: Danson zheng` / `@Date` / `@Description`（中文写用途/功能/注意事项）
- 写代码前先简述思路；必须处理边界情况
- 关键节点、业务流转、API 调用都要打日志，中文标注日志含义，日志必须完善
- 及时 git 提交，`.gitignore` 随新增产物及时补充；README/CHANGELOG 保持同步

**踩过的坑（下次不要再踩）**：
1. HTTPS 推送 GitHub 需要凭证，本环境没有 → 提交做在本地，推送让用户手动或先 `gh auth login`
2. `git reset origin/main`（mixed）只改索引不动工作区，远端文件需要 `git restore <file>` 才真正落盘
3. zsh 的 for 循环列表里不能内联 `2>/dev/null`（parse error），用 if 判空或引号包路径
4. `du` 大目录（56G 的 Containers）耗时长，脚本要逐项判空、容忍单项失败
