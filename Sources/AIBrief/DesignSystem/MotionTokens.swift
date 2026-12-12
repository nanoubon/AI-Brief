import SwiftUI

// MARK: - Observable Clock (Targeted Invalidation for Timestamps Only)

@MainActor
@Observable
public final class AnimaClock {
    public var now: Date = .now

    public nonisolated init() {}

    public init(now: Date) {
        self.now = now
    }
}

// MARK: - Shared Environment Keys

private struct AnimaClockKey: EnvironmentKey {
    static let defaultValue = AnimaClock()
}

private struct IsWindowFullScreenKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

public extension EnvironmentValues {
    var animaClock: AnimaClock {
        get { self[AnimaClockKey.self] }
        set { self[AnimaClockKey.self] = newValue }
    }

    var isWindowFullScreen: Bool {
        get { self[IsWindowFullScreenKey.self] }
        set { self[IsWindowFullScreenKey.self] = newValue }
    }
}

private struct AnimaReduceMotionKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

public extension EnvironmentValues {
    /// System "Reduce motion" combined with the in-app override; set once at the window root.
    var animaReduceMotion: Bool {
        get { self[AnimaReduceMotionKey.self] }
        set { self[AnimaReduceMotionKey.self] = newValue }
    }
}

public enum AnimaMotion {
    /// Quick, critically damped — selection, toggles, small layout changes.
    public static let snappySpring = Animation.spring(response: 0.32, dampingFraction: 0.88)
    /// Unhurried settle for content arriving (reader body, feed reveal).
    public static let editorialSpring = Animation.smooth(duration: 0.45)
    /// Panels and large surfaces; a touch of give so they feel physical.
    public static let fluidSpring = Animation.spring(response: 0.46, dampingFraction: 0.84)
    public static let exitEase = Animation.easeOut(duration: 0.2)
    public static let hover = Animation.easeOut(duration: 0.18)
    public static let press = Animation.spring(response: 0.22, dampingFraction: 0.72)

    public static func resolved(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }
}

// MARK: - Button Styles

public struct AnimaPressableButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.animaReduceMotion) private var envReduceMotion

    let pressScale: CGFloat
    let reduceMotion: Bool

    public init(pressScale: CGFloat = 0.975, reduceMotion: Bool = false) {
        self.pressScale = pressScale
        self.reduceMotion = reduceMotion
    }

    public func makeBody(configuration: Configuration) -> some View {
        let reduced = reduceMotion || envReduceMotion
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? pressScale : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1.0) : 0.40)
            .animation(AnimaMotion.resolved(AnimaMotion.press, reduceMotion: reduced), value: configuration.isPressed)
    }
}

/// No hover tracking: icon buttons sit on every feed card, and per-button tracking areas cost frames while scrolling.
public struct AnimaIconButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled

    let size: CGFloat
    let reduceMotion: Bool

    public init(size: CGFloat = 30, reduceMotion: Bool = false) {
        self.size = size
        self.reduceMotion = reduceMotion
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: size, height: size)
            .background(
                Circle()
                    .fill(configuration.isPressed ? AnimaPalette.hoverOverlay(scheme) : Color.clear)
            )
            .contentShape(Circle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1.0) : 0.36)
    }
}

// MARK: - Shimmer & Entrance

private struct AnimaShimmerModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.animaReduceMotion) private var envReduceMotion
    let isActive: Bool
    let reduceMotion: Bool

    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        if isActive && !(reduceMotion || envReduceMotion) {
            content
                .overlay {
                    GeometryReader { proxy in
                        let width = proxy.size.width
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(scheme == .dark ? 0.06 : 0.45), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: width * 0.6)
                        .offset(x: phase * width * 1.3)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: false)) {
                        phase = 1.1
                    }
                }
        } else {
            content
        }
    }
}

private struct AnimaEntranceModifier: ViewModifier {
    @Environment(\.animaReduceMotion) private var envReduceMotion
    let index: Int
    let isVisible: Bool
    let shouldAnimate: Bool
    let reduceMotion: Bool

    @State private var hasAppeared = false

    func body(content: Content) -> some View {
        let animated = shouldAnimate && !(reduceMotion || envReduceMotion)
        let shown = !animated || (hasAppeared && isVisible)
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 10)
            .onAppear {
                guard animated, !hasAppeared else { return }
                // Cap the stagger so late items never feel like they are waiting in line.
                let delay = Double(min(index, 6)) * 0.035
                withAnimation(AnimaMotion.editorialSpring.delay(delay)) {
                    hasAppeared = true
                }
            }
    }
}

public extension View {
    func animaShimmer(isActive: Bool = true, reduceMotion: Bool = false) -> some View {
        modifier(AnimaShimmerModifier(isActive: isActive, reduceMotion: reduceMotion))
    }

    func animaStaggeredEntrance(
        index: Int,
        isVisible: Bool,
        shouldAnimate: Bool = true,
        reduceMotion: Bool = false
    ) -> some View {
        modifier(
            AnimaEntranceModifier(
                index: index,
                isVisible: isVisible,
                shouldAnimate: shouldAnimate,
                reduceMotion: reduceMotion
            )
        )
    }

    func animaInteractiveCard(
        isSelected: Bool = false,
        cornerRadius: CGFloat = AnimaRadius.md
    ) -> some View {
        animaCardSurface(
            cornerRadius: cornerRadius,
            isHighlighted: false,
            isSelected: isSelected
        )
    }

    /// Hover tracking that animates its own state change (respects reduce motion).
    /// Keep it off views inside the scrolling feed.
    func animaHover(_ isHovered: Binding<Bool>, reduceMotion: Bool) -> some View {
        onHover { hovering in
            withAnimation(AnimaMotion.resolved(AnimaMotion.hover, reduceMotion: reduceMotion)) {
                isHovered.wrappedValue = hovering
            }
        }
    }
}
