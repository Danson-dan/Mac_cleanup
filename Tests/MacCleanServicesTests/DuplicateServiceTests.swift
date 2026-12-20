/**
 * @Author: Danson zheng
 * @Date: 2026-12-20
 * @Description: 重复文件保留建议评分测试 —— 验证多维评分（位置优先级/路径深度/时间）的排序正确性。
 */

import Foundation
import Testing
import ScannerKit
@testable import MacCleanCore
@testable import MacCleanServices

@Suite("重复文件保留建议")
struct DuplicateKeepSuggestionTests {

    private func record(_ path: String, mtime: Date = Date()) -> FileRecord {
        FileRecord(path: URL(fileURLWithPath: path), sizeBytes: 100, isRegularFile: true, modifiedAt: mtime, isICloudPlaceholder: false)
    }

    /// 位置优先级：文档 > 图片 > 主目录其他 > 桌面 > 下载 > 缓存 > 废纸篓
    @Test("位置优先级排序")
    func locationPriority() {
        let service = DuplicateService()
        let home = NSHomeDirectory()
        let doc = service.keepScore(record(home + "/Documents/a.txt"))
        let pictures = service.keepScore(record(home + "/Pictures/a.txt"))
        let other = service.keepScore(record(home + "/Projects/a.txt"))
        let desktop = service.keepScore(record(home + "/Desktop/a.txt"))
        let download = service.keepScore(record(home + "/Downloads/a.txt"))
        let cache = service.keepScore(record(home + "/Library/Caches/x/a.txt"))
        let trash = service.keepScore(record(home + "/.Trash/a.txt"))

        #expect(doc.location > pictures.location)
        #expect(pictures.location > other.location)
        #expect(other.location > desktop.location)
        #expect(desktop.location > download.location)
        #expect(download.location > cache.location)
        #expect(cache.location > trash.location)
    }

    /// 同位置下路径越短越优先（少嵌套更像主文件）
    @Test("路径深度优先")
    func shorterPathPreferred() {
        let service = DuplicateService()
        let shallow = service.keepScore(record("/Users/test/Documents/a.txt"))
        let deep = service.keepScore(record("/Users/test/Documents/x/y/z/a.txt"))
        #expect(shallow.depth < deep.depth)
    }

    /// 同位置同深度下修改时间越早越优先（原始文件）
    @Test("时间越早越优先")
    func earlierMtimePreferred() {
        let service = DuplicateService()
        let old = service.keepScore(record("/Users/test/Documents/a.txt", mtime: Date(timeIntervalSince1970: 1000)))
        let new = service.keepScore(record("/Users/test/Documents/a.txt", mtime: Date(timeIntervalSince1970: 2000)))
        #expect(old.mtime < new.mtime)
    }
}
