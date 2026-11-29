/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 扫描事件与文件记录模型 —— DirectoryScanner 的输出流类型。
 *               扫描过程通过 AsyncStream 实时回传进度与发现结果，UI/CLI 可边扫边显示。
 */

import Foundation

/// 单个文件的扫描记录（只含元数据，绝不读文件内容）
public struct FileRecord: Identifiable, Hashable, Sendable {
    /// 以路径为唯一标识
    public var id: String { path.standardizedFileURL.path(percentEncoded: false) }
    /// 文件路径
    public let path: URL
    /// 逻辑大小（字节）
    public let sizeBytes: Int64
    /// 是否常规文件（目录/符号链接为 false）
    public let isRegularFile: Bool
    /// 最后修改时间
    public let modifiedAt: Date?
    /// 是否为 iCloud 占位（内容未下载到本机）
    public let isICloudPlaceholder: Bool

    public init(path: URL, sizeBytes: Int64, isRegularFile: Bool, modifiedAt: Date?, isICloudPlaceholder: Bool) {
        self.path = path
        self.sizeBytes = sizeBytes
        self.isRegularFile = isRegularFile
        self.modifiedAt = modifiedAt
        self.isICloudPlaceholder = isICloudPlaceholder
    }
}

/// 扫描事件
public enum ScanEvent: Sendable {
    /// 进度心跳：已扫描条目数、累计字节、当前路径（UI 实时显示用）
    case progress(pathsScanned: Int, bytesSeen: Int64, currentPath: String)
    /// 发现一个文件记录
    case found(FileRecord)
    /// 扫描结束（含统计）
    case finished(ScanSummary)
}

/// 扫描统计摘要
public struct ScanSummary: Sendable {
    /// 扫描的路径条目数
    public let pathsScanned: Int
    /// 见过的文件总字节
    public let bytesSeen: Int64
    /// 错误数（权限/丢失等）
    public let errorCount: Int
    /// 耗时（秒）
    public let elapsedSeconds: Double

    public init(pathsScanned: Int, bytesSeen: Int64, errorCount: Int, elapsedSeconds: Double) {
        self.pathsScanned = pathsScanned
        self.bytesSeen = bytesSeen
        self.errorCount = errorCount
        self.elapsedSeconds = elapsedSeconds
    }
}
