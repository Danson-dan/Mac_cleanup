/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 管理员提权移动 —— /Library、/Applications 等系统域路径的删除需要 root 权限。
 *               方案：osascript 弹出系统管理员授权框，用 mv 把目标移入用户可写的暂存区，
 *               之后由 RestoreKit 正常入恢复区（清单一致、可还原）。
 *               注意：这是 v1 的过渡方案；正式版将换成 SMAppService 特权 helper（见 DESIGN.md 第 5 节）。
 */

import Foundation
import MacCleanCore
import os

/// 管理员提权操作
public enum PrivilegedMover {

    /// 暂存目录（用户可写，提权 mv 的落点）
    static var stagingDirectory: URL {
        AppDirectories.appSupport.appendingPathComponent("PrivilegedStaging", isDirectory: true)
    }

    /// 把一组系统域路径提权移入暂存区
    /// - Parameter paths: 绝对路径列表
    /// 提权执行拼接好的 shell 命令（PlistBuddy 等；调用方负责命令安全）
    public static func runAdminCommand(_ script: String) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        let escaped = "'" + script.replacingOccurrences(of: "'", with: "'\\''") + "'"
        process.arguments = ["-e", "do shell script \(escaped) with administrator privileges"]
        try process.run()
        let exitCode: Int32 = await withCheckedContinuation { continuation in
            process.terminationHandler = { task in
                continuation.resume(returning: task.terminationStatus)
            }
        }
        guard exitCode == 0 else {
            throw MacCleanError.permissionDenied("管理员授权执行失败（退出码 \(exitCode)）")
        }
    }

    /// - Returns: 成功移入暂存区的路径
    /// - Throws: 用户取消授权 / 执行失败
    public static func moveWithAdmin(paths: [String]) async throws -> [String] {
        guard !paths.isEmpty else { return [] }
        try FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)

        MacLog.service.infoPub("[提权] 开始管理员授权移动 \(paths.count) 个路径")
        let moveTo = stagingDirectory.path

        // 拼接 mv 命令：每条 mv 单独执行，失败不中断后续（mv -f 覆盖暂存区可能的重名）
        // 单引号转义：shell 中 '\'' 表示字面单引号
        func shellEscape(_ s: String) -> String {
            "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        let commands = paths.map { "mv -f \(shellEscape($0)) \(shellEscape(moveTo)) 2>/dev/null || true" }
        let script = commands.joined(separator: " && ")
        let appleScript = "do shell script \(shellEscape(script)) with administrator privileges"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", appleScript]

        let stderrPipe = Pipe()
        process.standardError = stderrPipe

        try process.run()
        let exitCode = await withCheckedContinuation { continuation in
            process.terminationHandler = { task in
                continuation.resume(returning: task.terminationStatus)
            }
        }

        if exitCode != 0 {
            let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let stderrText = String(data: stderrData, encoding: .utf8) ?? ""
            // 边界情况：用户点了取消（错误 -128）
            if stderrText.contains("User canceled") || stderrText.contains("-128") {
                MacLog.service.infoPub("[提权] 用户取消了管理员授权")
                throw MacCleanError.custom("已取消管理员授权，系统域路径未清理")
            }
            MacLog.service.errorPub("[提权] 授权移动失败，退出码 \(exitCode)：\(stderrText)")
            throw MacCleanError.permissionDenied("管理员授权移动失败：\(stderrText)")
        }

        // 校验哪些真的移进来了（mv || true 吞掉了单条失败）
        let moved = paths.filter { !FileManager.default.fileExists(atPath: $0) }
        let stillThere = paths.filter { FileManager.default.fileExists(atPath: $0) }
        if !stillThere.isEmpty {
            MacLog.service.infoPub("[提权] 部分路径未能移动（可能已不存在或权限特殊）：\(stillThere.count) 个")
        }
        MacLog.service.infoPub("[提权] 管理员移动完成：成功 \(moved.count)/\(paths.count)")
        return moved
    }
}
