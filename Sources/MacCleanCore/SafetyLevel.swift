/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 安全等级定义 —— 清理项的三级分类（safe/review/danger）。
 *               这是整个产品的信任基石：safe 默认勾选、review 默认不勾、danger 必须在设置里显式解锁。
 */

import Foundation

/// 清理项安全等级
public enum SafetyLevel: String, Codable, Sendable, Comparable, CaseIterable {
    /// 安全：可自动清理（系统缓存、日志等可重建内容）
    case safe
    /// 需确认：用户数据边缘，默认不勾选（旧会话记录、模型权重、构建产物等）
    case review
    /// 危险：默认锁定，必须在设置中显式解锁才能勾选（会话/记忆/配置等）
    case danger

    /// 中文标题（展示给用户）
    public var title: String {
        switch self {
        case .safe: return "安全"
        case .review: return "需确认"
        case .danger: return "危险"
        }
    }

    /// SF Symbol 图标名
    public var symbolName: String {
        switch self {
        case .safe: return "checkmark.shield.fill"
        case .review: return "exclamationmark.shield.fill"
        case .danger: return "lock.shield.fill"
        }
    }

    /// 扫描结果中是否默认勾选
    public var isDefaultSelected: Bool { self == .safe }

    /// 是否需要用户在设置里解锁后才能勾选
    public var requiresUnlock: Bool { self == .danger }

    /// 排序：safe < review < danger（按风险升序）
    public static func < (lhs: SafetyLevel, rhs: SafetyLevel) -> Bool {
        let order: [SafetyLevel] = [.safe, .review, .danger]
        return order.firstIndex(of: lhs)! < order.firstIndex(of: rhs)!
    }
}
