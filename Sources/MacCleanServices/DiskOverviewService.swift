/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 磁盘概览服务 —— 首页仪表盘的数据源：总容量、可用容量、用量占比。
 */

import Foundation
import MacCleanCore
import os

/// 磁盘概览数据
public struct DiskOverview: Sendable {
    /// 总容量（字节）
    public let totalCapacityBytes: Int64
    /// 可用容量（字节，考虑系统可自动清理的空间）
    public let freeBytes: Int64
    /// 已用占比（0~1）
    public var usedRatio: Double {
        guard totalCapacityBytes > 0 else { return 0 }
        return Double(totalCapacityBytes - freeBytes) / Double(totalCapacityBytes)
    }

    public init(totalCapacityBytes: Int64, freeBytes: Int64) {
        self.totalCapacityBytes = totalCapacityBytes
        self.freeBytes = freeBytes
    }
}

/// 磁盘概览服务
public enum DiskOverviewService {

    /// 读取根卷磁盘概览
    public static func load() -> DiskOverview {
        let url = URL(fileURLWithPath: "/")
        do {
            let values = try url.resourceValues(forKeys: [
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey
            ])
            let total = Int64(values.volumeTotalCapacity ?? 0)
            let free = Int64(values.volumeAvailableCapacityForImportantUsage ?? 0)
            MacLog.service.debugPub("[磁盘概览] 总容量 \(ByteSize.humanReadable(total))，可用 \(ByteSize.humanReadable(free))")
            return DiskOverview(totalCapacityBytes: total, freeBytes: free)
        } catch {
            // 边界情况：资源值读取失败（极少见），返回零值让 UI 显示"未知"
            MacLog.service.errorPub("[磁盘概览] 读取磁盘容量失败：\(error.localizedDescription)")
            return DiskOverview(totalCapacityBytes: 0, freeBytes: 0)
        }
    }
}
