/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: MacClean 自身数据目录管理 —— 恢复区、配置等固定位置集中定义。
 *               注意：所有目录在使用前必须 ensureCreated()，避免运行中途因目录缺失报错。
 */

import Foundation

/// 应用自身目录
public enum AppDirectories {
    /// ~/Library/Application Support/MacClean
    public static var appSupport: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/MacClean", isDirectory: true)
    }

    /// 受管废纸篓（恢复区）根目录
    public static var restoreBin: URL {
        appSupport.appendingPathComponent("RestoreBin", isDirectory: true)
    }

    /// 恢复区清单文件（记录每个被移入项的原路径等信息）
    public static var restoreManifest: URL {
        appSupport.appendingPathComponent("restore_manifest.json", isDirectory: false)
    }

    /// 规则热更新目录（用户自定义规则覆盖内置规则）
    public static var customRulesDir: URL {
        appSupport.appendingPathComponent("CustomRules", isDirectory: true)
    }

    /// 扫描结果索引缓存目录（DirectoryScanner 短路复用，减少重复全盘扫描）
    public static var scanIndex: URL {
        appSupport.appendingPathComponent("ScanIndex", isDirectory: true)
    }

    /// 文件哈希缓存目录（HashCache 复用，减少重复读文件内容）
    public static var hashCache: URL {
        appSupport.appendingPathComponent("HashCache", isDirectory: true)
    }

    /// 目录体积缓存目录（VolumeCache 复用，减少重复递归测量）
    public static var volumeCache: URL {
        appSupport.appendingPathComponent("VolumeCache", isDirectory: true)
    }

    /// 确保所有自身目录存在（幂等）
    public static func ensureCreated() throws {
        let dirs: [URL] = [appSupport, restoreBin, customRulesDir, scanIndex, hashCache, volumeCache]
        for dir in dirs {
            if !FileManager.default.fileExists(atPath: dir.path) {
                MacLog.core.infoPub("[核心] 创建应用数据目录：\(dir.path)")
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
    }
}

/// 字节大小格式化工具
public enum ByteSize {
    /// 将字节数格式化为人类可读字符串（自动选择 KB/MB/GB）
    public static func humanReadable(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
