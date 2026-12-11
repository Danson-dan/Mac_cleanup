/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 大文件扫描服务 —— 扫描用户主目录，按阈值过滤大文件并分类标注。
 *               iCloud 占位文件自动标记（大小为 0，不可清理）。
 */

import Foundation
import MacCleanCore
import ScannerKit
import os

/// 大文件扫描结果
public struct LargeFileScanResult: Sendable {
    /// 大文件列表（按大小降序，最多 topN 条）
    public let items: [CleanItem]
    /// 扫描总耗时
    public let elapsedSeconds: Double
}

/// 大文件扫描服务
public enum LargeFileService {

    /// 文件类别标注（按扩展名）
    public static func categoryLabel(for url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "mp4", "mov", "mkv", "avi", "wmv", "flv", "webm", "m4v":
            return "视频"
        case "dmg", "iso", "pkg", "xip", "img":
            return "镜像/安装包"
        case "zip", "tar", "gz", "bz2", "xz", "7z", "rar", "tgz":
            return "归档"
        case "gguf", "safetensors", "onnx", "pt", "pth", "bin", "ckpt", "mlmodel", "mlpackage":
            return "模型权重"
        case "pdf":
            return "文档"
        default:
            return "其他"
        }
    }

    /// 扫描大文件
    /// - Parameters:
    ///   - minFileSize: 最小阈值（字节）
    ///   - root: 扫描根（默认用户主目录）
    ///   - topN: 最多返回条数
    ///   - onProgress: 进度回调（中文行：已遍历条数 + 当前路径）
    public static func scan(
        minFileSize: Int64,
        root: URL? = nil,
        topN: Int = 300,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async -> LargeFileScanResult {
        let startTime = Date()
        let scanRoot = root ?? URL(fileURLWithPath: NSHomeDirectory())
        MacLog.service.infoPub("[大文件] 开始扫描：\(scanRoot.path)，阈值 \(ByteSize.humanReadable(minFileSize))")

        let scanner = DirectoryScanner(root: scanRoot, minFileSize: minFileSize, includeDirectories: false, progressInterval: 400, useCache: true)
        var records: [FileRecord] = []

        for await event in scanner.scan() {
            switch event {
            case .found(let record):
                records.append(record)
                if records.count % 10 == 0 {
                    onProgress?("[大文件] 已发现 \(records.count) 个")
                }
            case .progress(let pathsScanned, _, let currentPath):
                onProgress?("[遍历] \(pathsScanned) 项 · \(currentPath)")
            case .finished:
                break
            }
        }

        // 排序截断 + 转换为 CleanItem
        let sorted = records.sorted { $0.sizeBytes > $1.sizeBytes }.prefix(topN)
        var items: [CleanItem] = []
        for record in sorted {
            items.append(CleanItem(
                path: record.path,
                displayName: record.path.lastPathComponent,
                sizeBytes: record.sizeBytes,
                isDirectory: false,
                safety: .review,
                source: .largeFile,
                groupID: categoryLabel(for: record.path),
                note: record.isICloudPlaceholder ? "iCloud 占位文件（内容未下载）" : categoryLabel(for: record.path),
                modifiedAt: record.modifiedAt,
                isICloudPlaceholder: record.isICloudPlaceholder
            ))
        }

        let elapsed = Date().timeIntervalSince(startTime)
        let totalBytes = items.reduce(Int64(0)) { $0 + $1.sizeBytes }
        MacLog.service.infoPub("[大文件] 扫描完成：\(items.count) 个大文件，合计 \(ByteSize.humanReadable(totalBytes))，耗时 \(String(format: "%.1f", elapsed)) 秒")
        return LargeFileScanResult(items: items, elapsedSeconds: elapsed)
    }
}
