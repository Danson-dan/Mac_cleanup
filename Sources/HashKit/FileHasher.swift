/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 文件内容哈希 —— 重复文件检测的核心工具。
 *               两级哈希策略（Czkawka 思路）：
 *               1. 部分指纹：首尾各 4KB + 文件大小 → SHA256（快速预筛，绝大多数重复在此被排除）；
 *                  采样量对齐 Czkawka 的 PREHASHING_BUFFER_SIZE=4KB（首+尾共 8KB），
 *                  相比旧版 64KB 首尾（128KB）预筛阶段 IO 降到 1/16，正确性由全量哈希兜底。
 *               2. 全量哈希：256KB 分块流式 SHA256（精确判定）。
 *               注意：大文件全量哈希是 IO 密集操作，必须只在预筛后的候选上调用。
 */

import Foundation
import CryptoKit
import MacCleanCore
import os

/// 文件哈希工具
public enum FileHasher {

    /// 部分指纹采样块大小（首尾各采样，对齐 Czkawka PREHASHING_BUFFER_SIZE = 4KB）
    static let sampleBlockSize = 4 * 1024

    /// 计算部分指纹（小文件整文件哈希；大文件首尾各 64KB + 文件大小）
    /// 设计要点：
    /// 1. 文件 ≤ 128KB 时读取全部内容 —— 指纹与全量哈希一致，杜绝中尾部差异漏检；
    /// 2. 大文件首尾采样时混入文件大小，避免"同采样块不同长度"的指纹碰撞。
    public static func partialFingerprint(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let fileSize = (attributes[.size] as? Int64) ?? 0
            let wholeFileThreshold = Int64(sampleBlockSize) * 2

            // 边界情况：小文件直接读整文件（保证与全量哈希一致）
            let head = try handle.read(upToCount: fileSize <= wholeFileThreshold ? Int(fileSize) : sampleBlockSize) ?? Data()
            var tail = Data()
            if fileSize > wholeFileThreshold {
                try handle.seek(toOffset: UInt64(max(0, fileSize - Int64(sampleBlockSize))))
                tail = try handle.read(upToCount: sampleBlockSize) ?? Data()
            }

            var hasher = SHA256()
            hasher.update(data: head)
            hasher.update(data: tail)
            // 部分覆盖时混入文件大小防碰撞；完全覆盖时保持纯内容哈希
            let coveredBytes = Int64(head.count + tail.count)
            if coveredBytes < fileSize {
                hasher.update(data: withUnsafeBytes(of: fileSize) { Data($0) })
            }
            let digest = hasher.finalize()
            return digest.map { String(format: "%02x", $0) }.joined().prefix(32).description
        } catch {
            MacLog.hash.debugPub("[哈希] 部分指纹失败：\(url.path)，错误：\(error.localizedDescription)")
            return nil
        }
    }

    /// 全量哈希（256KB 分块流式，避免整文件载入内存）
    public static func fullHash(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        let chunkSize = 256 * 1024
        var hasher = SHA256()
        do {
            while let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
                hasher.update(data: chunk)
            }
        } catch {
            MacLog.hash.debugPub("[哈希] 全量哈希失败：\(url.path)，错误：\(error.localizedDescription)")
            return nil
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// 逐字节比较两个文件是否完全相同（分块读取，避免整文件载入内存）。
    /// 用于全量哈希命中后的最终确认（fdupes 的 cmp 阶段），杜绝哈希碰撞导致的误判。
    /// 先比大小（快速短路），再逐块比较内容。
    public static func areByteIdentical(_ a: URL, _ b: URL) -> Bool {
        // 快速短路：大小不同必然不同
        let attrsA = try? FileManager.default.attributesOfItem(atPath: a.path)
        let attrsB = try? FileManager.default.attributesOfItem(atPath: b.path)
        let sizeA = (attrsA?[.size] as? Int64) ?? -1
        let sizeB = (attrsB?[.size] as? Int64) ?? -1
        guard sizeA >= 0, sizeA == sizeB else { return false }
        // 同一路径直接相等
        if a.standardizedFileURL.path == b.standardizedFileURL.path { return true }

        guard let ha = try? FileHandle(forReadingFrom: a),
              let hb = try? FileHandle(forReadingFrom: b) else { return false }
        defer { try? ha.close(); try? hb.close() }

        let chunkSize = 1024 * 1024
        do {
            while true {
                let da = try ha.read(upToCount: chunkSize) ?? Data()
                let db = try hb.read(upToCount: chunkSize) ?? Data()
                if da != db { return false }
                if da.isEmpty { return true }
            }
        } catch {
            MacLog.hash.debugPub("[哈希] 逐字节比较失败：\(a.path) vs \(b.path)，错误：\(error.localizedDescription)")
            return false
        }
    }
}
