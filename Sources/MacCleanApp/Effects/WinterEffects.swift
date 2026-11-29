/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 冬季彩蛋特效引擎 —— 全屏下雪覆盖窗 + 主窗口顶部积雪 + 屏幕底部雪地与挖雪机。
 *               结构：每屏一个透明 NSPanel（floating 层、忽略鼠标）承载 SnowfallView；
 *               主屏底部一个 PlowPanel 承载 PlowView（雪地高度场 + 🚜 循环开过铲雪）；
 *               主窗口顶部 SnowCapView 由 MainView overlay 挂载，窗口移动（抖动）时积雪掉落。
 *               注意：全屏覆盖窗不可点击、不抢焦点，保证不干扰正常使用；开关持久化 UserDefaults。
 */

import SwiftUI
import AppKit
import MacCleanCore
import os

/// 冬季特效总控
@Observable
@MainActor
final class WinterEffectsController {
    static let shared = WinterEffectsController()

    private static let enabledKey = "macclean.winterEffects"
    private var overlayWindows: [NSWindow] = []
    /// 阵风时间戳（窗口抖动时雪加速掉落）
    var gustUntil: TimeInterval = 0
    /// 积雪重置时间（抖动后重新生长）
    var capResetAt = Date()

    var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "macclean.winterEffects") }
        set {
            UserDefaults.standard.set(newValue, forKey: "macclean.winterEffects")
            apply()
            MacLog.app.infoPub("[特效] 冬季特效：\(newValue ? "开启" : "关闭")")
        }
    }

    private init() {}

    /// 按开关状态显示/隐藏所有覆盖窗
    func apply() {
        if enabled {
            if overlayWindows.isEmpty { show() }
        } else {
            hide()
        }
    }

    /// 窗口抖动回调：积雪掉落重新生长 + 全屏阵风
    func shake() {
        capResetAt = Date()
        gustUntil = Date().timeIntervalSinceReferenceDate + 2.5
    }

    private func show() {
        // 每屏一个下雪覆盖层
        for screen in NSScreen.screens {
            let panel = makeOverlayPanel(screen: screen)
            panel.contentView = NSHostingView(rootView: SnowfallView().ignoresSafeArea())
            panel.orderFrontRegardless()
        panel.setFrame(screen.frame, display: true)
        panel.displayIfNeeded()
            overlayWindows.append(panel)
        }
        // 主屏底部雪地 + 挖雪机
        if let mainScreen = NSScreen.main {
            let panel = makeOverlayPanel(screen: mainScreen)
            panel.contentView = NSHostingView(rootView: PlowView().ignoresSafeArea())
            panel.orderFrontRegardless()
            panel.setFrame(mainScreen.frame, display: true)
        panel.displayIfNeeded()
            overlayWindows.append(panel)
        }
        MacLog.app.infoPub("[特效] 覆盖窗已创建：\(overlayWindows.count) 个")
    }

    private func hide() {
        for window in overlayWindows { window.close() }
        overlayWindows = []
    }

    private func makeOverlayPanel(screen: NSScreen) -> NSPanel {
        let panel = NSPanel(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        return panel
    }
}

/// 雪片粒子
struct SnowParticle: Identifiable {
    let id: Int
    var x: Double        // 0~1
    var y: Double        // 0~1
    let size: Double
    let speed: Double    // 每秒下落（0~1 屏高比例）
    let sway: Double     // 摇摆幅度
    let phase: Double
    /// 层级：0 远景小点 / 1 中景圆片 / 2 近景大雪花
    var tier: Int
    var spin: Double
}

/// 全屏下雪层 —— 位置为时间纯函数（无状态，必然流动）；三层雪花营造景深
struct SnowfallView: View {
    /// 三层粒子生成
    // 起始时间（相对时间避免大数精度丢失）
    @State private var startDate = Date()
    @State private var particles: [SnowParticle] = {
        var list: [SnowParticle] = []
        for index in 0..<220 {
            let tier = index < 110 ? 0 : (index < 180 ? 1 : 2)
            var size = 6.0
            var speed = 0.06
            if tier == 0 {
                size = Double.random(in: 1.5...3)
                speed = Double.random(in: 0.025...0.05)
            } else if tier == 1 {
                size = Double.random(in: 5...9)
                speed = Double.random(in: 0.05...0.09)
            } else {
                size = Double.random(in: 13...24)
                speed = Double.random(in: 0.09...0.16)
            }
            list.append(SnowParticle(
                id: index,
                x: Double.random(in: 0...1),
                y: Double.random(in: 0...1),
                size: size,
                speed: speed,
                sway: Double.random(in: 14...34),
                phase: Double.random(in: 0...6.28),
                tier: tier,
                spin: Double.random(in: -1.2...1.2)
            ))
        }
        return list
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tlContext in
            Canvas { context, size in
                let t = tlContext.date.timeIntervalSince(startDate)
                let gust = t < WinterEffectsController.shared.gustUntil ? 2.6 : 1.0
                for p in particles {
                    // 位置 = 时间纯函数（取模循环下落）
                    let y = (p.y + t * p.speed * gust).truncatingRemainder(dividingBy: 1.1) * size.height
                    let x = (p.x + sin(t * 1.2 + p.phase) * p.sway / size.width) * size.width

                    switch p.tier {
                    case 2:
                        // 近景：大雪粒（圆点 + 光环）
                        let rect = CGRect(x: x - p.size / 2, y: y - p.size / 2, width: p.size, height: p.size)
                        context.opacity = 0.9
                        context.fill(Path(ellipseIn: rect.applying(CGAffineTransform(scaleX: 1, y: 0.8))), with: .color(.white))
                        context.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.6)), lineWidth: 1.2)
                        context.opacity = 1
                    case 1:
                        let rect = CGRect(x: x - p.size / 2, y: y - p.size / 2, width: p.size, height: p.size)
                        context.fill(Path(ellipseIn: rect.applying(CGAffineTransform(scaleX: 1, y: 0.75))), with: .color(.white.opacity(0.8)))
                    default:
                        let rect = CGRect(x: x, y: y, width: p.size, height: p.size)
                        context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.45)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// 屏幕底部雪地 + 挖雪机
struct PlowView: View {
    /// 雪地高度场（60 段，0~1）
    @State private var heights: [Double] = Array(repeating: 0, count: 60)
    @State private var grew = false
    @State private var startDate = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tlContext in
            Canvas { context, size in
                let t = tlContext.date.timeIntervalSince(startDate)
                let segments = heights.count
                let segmentWidth = size.width / CGFloat(segments)
                let maxHeight = size.height * 0.75

                // 雪缓慢生长（初次直接到位）
                if !grew {
                    for index in heights.indices { heights[index] = 1 }
                    grew = true
                }

                // 挖雪机往复行驶：右 → 左 → 右
                let span = size.width + 160
                let u = (t * 130).truncatingRemainder(dividingBy: span * 2)
                let goingRight = u < span
                let plowX = goingRight ? u - 80 : span * 2 - u - 80
                let plowSegment = Int(plowX / segmentWidth)
                // 铲斗前方两段清雪（双向）
                for seg in [plowSegment + (goingRight ? 1 : -1), plowSegment + (goingRight ? 2 : -2)] {
                    if seg >= 0 && seg < segments { heights[seg] = 0 }
                }
                if plowSegment >= 0 && plowSegment < segments { heights[plowSegment] = 0 }

                // 画雪地
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for (index, height) in heights.enumerated() {
                    let h = CGFloat(height) * maxHeight + sin(Double(index) * 0.8) * 3
                    path.addLine(to: CGPoint(x: CGFloat(index) * segmentWidth, y: size.height - h))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .linearGradient(
                    Gradient(colors: [.white, Color(hex: 0xDDEBFF)]),
                    startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)
                ))

                // 画挖雪机（emoji，车头方向向右）
                let truckY = size.height - 120
                context.draw(Text("🚜").font(.system(size: 56)), at: CGPoint(x: plowX, y: truckY))
            }
        }
        .allowsHitTesting(false)
    }
}

/// 主窗口顶部积雪条（抖动掉落）
struct SnowCapView: View {
    @Environment(WinterEffectsController.self) private var effects
    @State private var startDate = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 10.0)) { tlContext in
            Canvas { context, size in
                // 积雪随下雪不断堆积（45 秒长满），抖动后重新生长
                let t = tlContext.date.timeIntervalSince(startDate)
                let level = min(1, tlContext.date.timeIntervalSince(effects.capResetAt) / 45)
                var path = Path()
                path.move(to: CGPoint(x: 0, y: 0))
                for x in stride(from: 0.0, through: Double(size.width), by: 6) {
                    let xi = Int(x / 6)
                    let pile = 0.55 + 0.45 * sin(Double(xi) * 0.9)
                    let h = level * 18 * max(0.2, pile) + sin(x * 0.06 + t * 0.4) * 1.5
                    path.addLine(to: CGPoint(x: x, y: h))
                }
                path.addLine(to: CGPoint(x: size.width, y: 0))
                path.closeSubpath()
                context.fill(path, with: .color(.white.opacity(0.94)))
            }
        }
        .frame(height: 22)
        .allowsHitTesting(false)
    }
}
