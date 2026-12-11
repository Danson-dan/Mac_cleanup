/**
 * @Author: Danson zheng
 * @Date: 2026-11-29
 * @Description: 全局视觉主题 —— 参照"渐变品牌栏 + 暗色卡片网格"设计语言。
 *               深空蓝背景 + 玻璃卡片（白 6% 填充/白 9% 描边）+ 青蓝→品牌蓝渐变 CTA + 蓝紫侧栏渐变。
 *               所有二级页面统一使用这里的色板与卡片样式，保证 Mac 暗色质感的一致性。
 */

import SwiftUI

/// 主题色板与通用样式
enum Theme {

    // MARK: - 色板

    /// 右侧内容区深空背景
    static let bg = Color(hex: 0x0B1220)
    /// 侧栏渐变（上→下：品牌蓝 → 紫）
    static let panelGradient = LinearGradient(
        colors: [Color(hex: 0xFF4D8D), Color(hex: 0x8B5CF6)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    /// CTA / 强调渐变（青 → 蓝）
    static let accentGradient = LinearGradient(
        colors: [Color(hex: 0x67E8F9), Color(hex: 0x3B82F6)],
        startPoint: .leading, endPoint: .trailing
    )
    /// 玻璃卡片填充 / 描边 / 悬停
    static let cardFill = Color.white.opacity(0.06)
    static let cardStroke = Color.white.opacity(0.09)
    static let cardHoverFill = Color.white.opacity(0.10)
    /// 分隔线
    static let divider = Color.white.opacity(0.08)
    /// 次级文字
    static let textSecondary = Color.white.opacity(0.62)
    static let textTertiary = Color.white.opacity(0.4)

    // MARK: - 模块强调色（网格卡片图标）

    static func tint(for page: Page) -> Color {
        switch page {
        case .systemClean: return Color(hex: 0x22D3EE)
        case .aiCache: return Color(hex: 0x818CF8)
        case .uninstall: return Color(hex: 0xF472B6)
        case .largeFiles: return Color(hex: 0x34D399)
        case .spaceAnalysis: return Color(hex: 0x60A5FA)
        case .duplicates: return Color(hex: 0xFBBF24)
        case .images: return Color(hex: 0xA78BFA)
        case .launchItems: return Color(hex: 0xFB923C)
        case .restoreBin: return Color(hex: 0x94A3B8)
        }
    }
}

/// HEX 初始化（0xRRGGBB）
extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// 玻璃卡片样式修饰符
struct GlassCard: ViewModifier {
    var isHovered: Bool = false

    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(isHovered ? Theme.cardHoverFill : Theme.cardFill, in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(isHovered ? Theme.cardStroke.opacity(2) : Theme.cardStroke, lineWidth: 1)
            )
    }
}

/// 模块网格卡片（首页右侧）
struct ModuleCard: View {
    let page: Page
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button {
            action()
        } label: {
            HStack(spacing: 14) {
                // 图标瓷砖
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Theme.tint(for: page).opacity(0.14))
                    Image(systemName: page.symbolName)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Theme.tint(for: page))
                }
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 3) {
                    Text(page.rawValue)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(page.subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(16)
            .background(isHovered ? Theme.cardHoverFill : Theme.cardFill, in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(isHovered ? Theme.cardStroke.opacity(2) : Theme.cardStroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// 二级页面统一头部（返回 + 标题 + 副标题 + 右侧操作区）
struct PageHeader: View {
    let page: Page
    let onBack: () -> Void
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 12) {
            Button {
                onBack()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(page.rawValue)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
                Text(page.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            trailing
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }
}

/// 侧栏主视觉 —— 层叠六边形（呼应参考稿）
struct HexagonArtwork: View {
    /// 呼吸光晕动画
    @State private var isGlowing = false

    var body: some View {
        ZStack {
            // 背景装饰：错位六边形轮廓
            Image(systemName: "hexagon")
                .font(.system(size: 200, weight: .thin))
                .foregroundStyle(.white.opacity(0.07))
                .offset(x: 58, y: -40)
            Image(systemName: "hexagon")
                .font(.system(size: 130, weight: .thin))
                .foregroundStyle(.white.opacity(0.09))
                .offset(x: -80, y: 48)

            // 外圈虚线轨道
            Circle()
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 8]))
                .foregroundStyle(.white.opacity(0.28))
                .frame(width: 200, height: 200)

            // 呼吸光晕
            Circle()
                .fill(Color(hex: 0x67E8F9).opacity(0.35))
                .frame(width: 10, height: 10)
                .blur(radius: 2)
                .offset(x: 96, y: -66)
                .opacity(isGlowing ? 1 : 0.35)

            // 主体：渐变填充六边形 + 扫帚
            Image(systemName: "hexagon.fill")
                .font(.system(size: 124))
                .foregroundStyle(
                    LinearGradient(colors: [Color(hex: 0x7DF3FF), .white, Color(hex: 0x9BE7FF)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .shadow(color: Color(hex: 0x67E8F9).opacity(0.55), radius: 26, y: 8)
                .scaleEffect(isGlowing ? 1.02 : 1.0)

            Image(systemName: "paintbrush.pointed.fill")
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(Color(hex: 0x153E8C))
                .rotationEffect(.degrees(-10))
                .offset(x: 2, y: 4)

            // 内六边形描边（层次）
            Image(systemName: "hexagon")
                .font(.system(size: 76, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
                .offset(y: -2)
        }
        .frame(height: 230)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                isGlowing = true
            }
        }
    }
}
