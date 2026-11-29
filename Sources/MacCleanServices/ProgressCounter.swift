/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 并发进度计数器 —— 哈希/图片处理等多任务并发场景的进度汇总。
 *               线程安全；每处理 N 项或全部完成时回调一次中文进度行（如"全量哈希 120/450"）。
 */

import Foundation
import MacClearCore

/// 并发进度计数器
final class ProgressCounter: @unchecked Sendable {

    private let lock = NSLock()
    private var done = 0
    private let total: Int
    private let label: String
    private let onProgress: (@Sendable (String) -> Void)?

    init(label: String, total: Int, onProgress: (@Sendable (String) -> Void)?) {
        self.label = label
        self.total = max(1, total)
        self.onProgress = onProgress
    }

    /// 计数 +1（并发安全），达到间隔或总数时回调进度（同步方法，避免 async 上下文锁警告）
    func increment() {
        lock.lock()
        done += 1
        let current = done
        lock.unlock()
        // 每 20 项或最后一项回调一次，避免刷屏
        if current % 20 == 0 || current == total {
            onProgress?("[\(label)] \(current)/\(total)")
        }
    }
}
