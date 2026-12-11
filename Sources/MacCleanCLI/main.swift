/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: MacClean 命令行工具 —— 与 GUI 同一引擎层，方便脚本化与远程维护。
 *               子命令：
 *               - overview                磁盘概览
 *               - scan                    扫描系统垃圾候选（只读，不删除）
 *               - large                   大文件扫描诊断
 *               - space                   空间分析（体积树 + 分类占比，只读）
 *               - clean [--yes]           清理 safe 级候选（无 --yes 需交互确认）
 *               - restore list            恢复区清单
 *               - restore undo <id>       还原一条
 *               - restore purge           清理过期条目
 */

import Foundation
import MacCleanCore
import RestoreKit
import MacCleanServices

@main
struct MacCleanCLI {

    static func main() async {
        let arguments = CommandLine.arguments.dropFirst()
        guard let command = arguments.first else {
            printUsage()
            exit(0)
        }

        do {
            try AppDirectories.ensureCreated()
            let restoreBin = RestoreBin()
            await restoreBin.loadManifest()
            _ = try await restoreBin.purgeExpired()

            switch command {
            case "overview":
                try await runOverview()
            case "scan":
                try await runScan()
            case "ai":
                try await runAgentScan()
            case "large":
                try await runLargeScan()
            case "space":
                try await runSpaceAnalysis()
            case "clean":
                let assumeYes = arguments.contains("--yes")
                try await runClean(assumeYes: assumeYes, restoreBin: restoreBin)
            case "restore":
                try await runRestore(subArguments: Array(arguments.dropFirst()), restoreBin: restoreBin)
            case "--help", "-h", "help":
                printUsage()
            default:
                MacLog.cli.errorPub("[CLI] 未知命令：\(command)")
                printUsage()
                exit(2)
            }
        } catch {
            MacLog.cli.errorPub("[CLI] 执行失败：\(error.localizedDescription)")
            print("❌ 执行失败：\(error.localizedDescription)")
            exit(1)
        }
    }

    // MARK: - 子命令实现

    /// overview：磁盘概览
    private static func runOverview() async throws {
        let disk = DiskOverviewService.load()
        print("💾 磁盘概览")
        print("   总容量：\(ByteSize.humanReadable(disk.totalCapacityBytes))")
        print("   可用：\(ByteSize.humanReadable(disk.freeBytes))")
        print("   已用：\(String(format: "%.1f%%", disk.usedRatio * 100))")
        MacLog.cli.infoPub("[CLI] overview 命令完成")
    }

    /// scan：扫描系统垃圾（只读）
    private static func runScan() async throws {
        print("🔍 正在扫描系统垃圾…")
        let service = SystemCleanService(restoreBin: RestoreBin())
        let result = await service.scan()
        print("")
        print("🧹 可回收空间：\(ByteSize.humanReadable(result.totalBytes))（\(result.items.count) 项，耗时 \(String(format: "%.1f", result.elapsedSeconds)) 秒）")
        for item in result.items {
            let flag = item.safety == .safe ? "✅" : "⚠️ "
            print("  \(flag) \(ByteSize.humanReadable(item.sizeBytes).padding(toLength: 9, withPad: " ", startingAt: 0))  \(item.path.path)  [\(item.safety.title)]")
        }
        print("")
        print("执行 `macclean clean` 清理安全项（danger/review 项需在 GUI 中确认）")
        MacLog.cli.infoPub("[CLI] scan 命令完成：\(result.items.count) 项")
    }

    /// large：大文件扫描诊断
    private static func runLargeScan() async throws {
        print("📁 正在扫描大文件（≥100MB）…")
        let result = await LargeFileService.scan(minFileSize: 100 * 1024 * 1024)
        print("📁 发现 \(result.items.count) 个大文件，合计 \(ByteSize.humanReadable(result.items.reduce(0) { $0 + $1.sizeBytes }))")
        for item in result.items.prefix(10) {
            print("  \(ByteSize.humanReadable(item.sizeBytes))  \(item.path.path)")
        }
    }

    /// space：空间分析诊断（体积树 + 分类占比，便于快速定位占空间目录）
    private static func runSpaceAnalysis() async throws {
        let roots = ScanScopes.all().map { $0.path }
        print("📊 正在分析空间占用（\(roots.count) 个默认目录）…")
        let result = await SpaceAnalysisService.analyze(rootPaths: roots)
        print("💾 磁盘已用 \(ByteSize.humanReadable(result.usedBytes)) / 共 \(ByteSize.humanReadable(result.totalCapacityBytes))，扫描范围可见 \(ByteSize.humanReadable(result.roots.reduce(0) { $0 + $1.bytes }))（耗时 \(String(format: "%.1f", result.elapsedSeconds)) 秒）")

        // 分类占比
        print("\n🗂  按类型：")
        for stat in result.categoryStats {
            let bar = String(repeating: "█", count: max(1, Int(stat.bytes * 30 / max(result.roots.reduce(0) { $0 + $1.bytes }, 1))))
            print("  \(stat.category.rawValue.padding(toLength: 4, withPad: " ", startingAt: 0)) \(bar) \(ByteSize.humanReadable(stat.bytes))")
        }

        // 各根目录体积（顶层钻取入口）
        print("\n📁 各目录体积（顶层）：")
        for root in result.roots.sorted(by: { $0.bytes > $1.bytes }) {
            print("  \(ByteSize.humanReadable(root.bytes).padding(toLength: 9, withPad: " ", startingAt: 0))  \(root.path.path)")
        }
        MacLog.cli.infoPub("[CLI] space 命令完成，遍历 \(result.pathsScanned) 项")
    }

    /// ai：扫描 AI 工具目录（只读报告）
    private static func runAgentScan() async throws {
        print("🤖 正在扫描 AI 工具目录…")
        let service = AICacheService(restoreBin: RestoreBin())
        let results = await service.scan()
        let total = results.reduce(Int64(0)) { $0 + $1.sizeBytes }
        print("")
        print("🤖 AI 工具目录扫描：\(results.count) 条规则命中，合计 \(ByteSize.humanReadable(total))")
        for result in results {
            let blocked = result.blockedByRunning.isEmpty ? "" : "  ⏸️  \(result.blockedByRunning.joined(separator: ", ")) 运行中"
            let flag = result.safety == .safe ? "✅" : "⚠️ "
            print("  \(flag) \(ByteSize.humanReadable(result.sizeBytes).padding(toLength: 9, withPad: " ", startingAt: 0)) \(result.toolName) · \(result.displayPath)  [\(result.safety.title)]\(blocked)")
        }
        MacLog.cli.infoPub("[CLI] ai 命令完成：\(results.count) 条")
    }

    /// clean：清理 safe 级
    private static func runClean(assumeYes: Bool, restoreBin: RestoreBin) async throws {
        print("🔍 正在扫描…")
        let service = SystemCleanService(restoreBin: restoreBin)
        let result = await service.scan(includeReview: false)
        let safeItems = result.items.filter { $0.safety == .safe }
        let total = safeItems.reduce(Int64(0)) { $0 + $1.sizeBytes }

        guard !safeItems.isEmpty else {
            print("✨ 没有发现可清理的安全项")
            return
        }

        print("🧹 将清理 \(safeItems.count) 个安全项，共 \(ByteSize.humanReadable(total))")
        if !assumeYes {
            print("确认执行？(y/N) ", terminator: "")
            guard let input = readLine()?.lowercased(), input == "y" || input == "yes" else {
                print("已取消")
                return
            }
        }

        let execution = await service.clean(items: safeItems)
        print("✅ 已移入恢复区 \(execution.movedCount)/\(execution.attemptedCount) 项，释放 \(ByteSize.humanReadable(execution.freedBytes))")
        for note in execution.skippedNotes { print("  ⏭️  \(note)") }
        for note in execution.errorNotes { print("  ❌ \(note)") }
        print("所有清理项保留 30 天，可用 `macclean restore list` 查看、`macclean restore undo <id>` 还原")
        MacLog.cli.infoPub("[CLI] clean 命令完成：释放 \(execution.freedBytes) 字节")
    }

    /// restore：恢复区管理
    private static func runRestore(subArguments: [String], restoreBin: RestoreBin) async throws {
        guard let action = subArguments.first else {
            printUsage()
            return
        }
        switch action {
        case "list":
            let entries = await restoreBin.allEntries()
            if entries.isEmpty {
                print("恢复区为空")
                return
            }
            print("🗑️  恢复区共 \(entries.count) 条，占用 \(ByteSize.humanReadable(await restoreBin.totalSizeBytes()))")
            for entry in entries {
                print("  [\(entry.movedAt.formatted(date: .abbreviated, time: .shortened))] \(entry.displayName)  ←  \(entry.originalPath)  (id: \(entry.id))")
            }
        case "undo":
            guard let id = subArguments.dropFirst().first else {
                print("用法：macclean restore undo <id>")
                exit(2)
            }
            try await restoreBin.restore(entryID: id)
            print("✅ 已还原：\(id)")
        case "purge":
            let purged = try await restoreBin.purgeExpired()
            print("✅ 已清理 \(purged) 条过期条目")
        default:
            print("未知子命令：\(action)")
            printUsage()
            exit(2)
        }
        MacLog.cli.infoPub("[CLI] restore \(action) 命令完成")
    }

    /// 帮助信息
    private static func printUsage() {
        print("""
        MacClean — Mac 垃圾清理与卸载工具（CLI）

        用法：
          macclean overview              磁盘概览
          macclean scan                  扫描系统垃圾候选（只读）
          macclean ai                    扫描 AI 工具目录（只读报告）
          macclean clean [--yes]         清理安全项（--yes 跳过确认）
          macclean space                 空间分析（体积树 + 分类占比，只读）
          macclean restore list          查看恢复区
          macclean restore undo <id>     还原一条
          macclean restore purge         清理过期条目
        """)
    }
}
