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
    /// 主窗口积雪高度（0~1，抖动后归零再缓慢生长）
    var capLevel: Double = 0.6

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

    /// 窗口抖动回调：积雪掉落 + 全屏阵风
    func shake() {
        capLevel = 0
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
}

/// 全屏下雪层
struct SnowfallView: View {
    @State private var particles: [SnowParticle] = (0..<220).map { index in
        SnowParticle(
            id: index,
            x: Double.random(in: 0...1),
            y: Double.random(in: 0...1),
            size: Double.random(in: 2...7),
            speed: Double.random(in: 0.03...0.10),
            sway: Double.random(in: 12...30),
            phase: Double.random(in: 0...6.28)
        )
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            Canvas { context, size in
                let t = Date().timeIntervalSinceReferenceDate
                let gust = t < WinterEffectsController.shared.gustUntil ? 2.4 : 1.0
                for index in particles.indices {
                    var p = particles[index]
                    p.y += p.speed * gust / 60
                    if p.y > 1.02 { p.y = -0.02; p.x = Double.random(in: 0...1) }
                    let x = (p.x + sin(t * 1.4 + p.phase) * p.sway / size.width) * size.width
                    let y = p.y * size.height
                    let rect = CGRect(x: x, y: y, width: p.size, height: p.size)
                    let opacity = 0.9 - (p.size - 2) * 0.09
                    context.fill(Path(ellipseIn: rect.applying(CGAffineTransform(scaleX: 1, y: 0.72))), with: .color(.white.opacity(opacity)))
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

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            Canvas { context, size in
                let t = Date().timeIntervalSinceReferenceDate
                let segments = heights.count
                let segmentWidth = size.width / CGFloat(segments)
                let maxHeight = size.height * 0.75

                // 雪缓慢生长（初次直接到位）
                if !grew {
                    for index in heights.indices { heights[index] = 1 }
                    grew = true
                }

                // 挖雪机位置：循环开过
                let plowX = (t * 110).truncatingRemainder(dividingBy: size.width + 160) - 80
                let plowSegment = Int(plowX / segmentWidth)
                if plowSegment >= 0 && plowSegment < segments {
                    for fix in max(0, plowSegment - 1)...min(segments - 1, plowSegment + 1) { heights[fix] = 0 }
                }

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
                let truckY = size.height - 26
                context.draw(Text("🚜").font(.system(size: 30)), at: CGPoint(x: plowX, y: truckY))
            }
        }
        .allowsHitTesting(false)
    }
}

/// 主窗口顶部积雪条（抖动掉落）
struct SnowCapView: View {

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 10.0)) { context in
            Canvas { context, size in
                let t = Date().timeIntervalSinceReferenceDate
                let capHeight = WinterEffectsController.shared.capLevel * 16
                var path = Path()
                path.move(to: CGPoint(x: 0, y: 0))
                for x in stride(from: 0.0, through: Double(size.width), by: 8) {
                    let wave = sin(x * 0.05 + t * 0.6) * 2.2
                    path.addLine(to: CGPoint(x: x, y: capHeight + wave))
                }
                path.addLine(to: CGPoint(x: size.width, y: 0))
                path.closeSubpath()
                context.fill(path, with: .color(.white.opacity(0.92)))
            }
        }
        .frame(height: 20)
        .allowsHitTesting(false)
    }
}
