import Foundation
import SwiftUI
import AppKit
import AIBriefCore

public enum AppAppearance: String, CaseIterable, Codable, Identifiable, Sendable {
    case dark
    case light
    case system

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dark: return "Dark"
        case .light: return "Light"
        case .system: return "Follow System"
        }
    }

    public var symbolName: String {
        switch self {
        case .dark: return "moon.stars.fill"
        case .light: return "sun.max.fill"
        case .system: return "circle.lefthalf.filled"
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

public enum FeedLayoutMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case magazine
    case list

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .magazine: return "Magazine"
        case .list: return "Editorial List"
        }
    }

    public var symbolName: String {
        switch self {
        case .magazine: return "square.grid.2x2"
        case .list: return "list.bullet.rectangle"
        }
    }
}

public enum FeedSortOrder: String, CaseIterable, Codable, Identifiable, Sendable {
    case latest
    case labsFirst

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .latest: return "Latest"
        case .labsFirst: return "Labs Priority"
        }
    }
}

public enum ReaderDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case reader
    case web

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .reader: return "Reader"
        case .web: return "Full Web"
        }
    }

    public var symbolName: String {
        switch self {
        case .reader: return "doc.plaintext"
        case .web: return "safari"
        }
    }
}

public enum AnimaRadius {
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 20
    public static let pill: CGFloat = 999
}

public enum AnimaSpacing {
    public static let xxs: CGFloat = 4
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 20
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
}

public enum AnimaPalette {
    public static let defaultBrandHex = "#C4623E"
    public static let heroCtaInk = Color(hex: "#151311")
    public static let bookmarkActiveOnPhoto = Color(hex: "#F2C46B")

    public static func canvasBase(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#100F0E") : Color(hex: "#F4F1EA")
    }

    public static func readerSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#161513") : Color(hex: "#FFFDF9")
    }

    public static func sidebarSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#141311") : Color(hex: "#F9F7F2")
    }

    public static func heroScrimBottom(_ scheme: ColorScheme) -> Color {
        Color(hex: "#0A0908").opacity(0.94)
    }

    public static func artBaseDark(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1F1D1A") : Color(hex: "#ECE7DE")
    }

    public static func artBaseDeep(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#171513") : Color(hex: "#E2DCD1")
    }

    public static func artGlyphInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white : Color(hex: "#1E293B")
    }

    public static func elevatedSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1E1C1A") : Color(hex: "#FFFFFF")
    }

    public static func codeBlockSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#0D0C0B") : Color(hex: "#F2EEE6")
    }

    public static func cardTint(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1A1917") : Color(hex: "#FFFDF9")
    }

    /// Fully opaque card surface for zero alpha-blending overdraw while scrolling.
    public static func cardSurfaceFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1A1917") : Color(hex: "#FFFDF9")
    }

    public static func hoverOverlay(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.045)
    }

    public static func textPrimary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#F2EEE8") : Color(hex: "#1A1816")
    }

    public static func textSecondary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#B8B0A5") : Color(hex: "#4A453F")
    }

    public static func textMuted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#8C857B") : Color(hex: "#6E685E")
    }

    public static func accentPrimary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#F08A62") : Color(hex: "#B8401C")
    }

    public static func accentButtonFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#EE845C") : Color(hex: "#B8401C")
    }

    public static func accentButtonForeground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1C0F09") : .white
    }

    public static func accentGlow(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#E9B262") : Color(hex: "#9A5A10")
    }

    public static func statusSuccess(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#86C48E") : Color(hex: "#2F7445")
    }

    public static func statusWarning(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#E5B85C") : Color(hex: "#94620A")
    }

    public static func statusDanger(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#EE8273") : Color(hex: "#B3261E")
    }

    public static func borderTop(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.09)
    }

    public static func borderBottom(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.07)
    }

    public static func specularBorder(_ scheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: [borderTop(scheme), borderBottom(scheme)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    public static func divider(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)
    }

    public static func skeletonBase(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.055)
    }

    /// Zero-allocation hex RGB parser (avoids Foundation Scanner/CharacterSet during scrolling).
    public static func parseHexRGB(_ hex: String) -> (r: Double, g: Double, b: Double) {
        var value: UInt32 = 0
        var digits = 0
        for byte in hex.utf8 {
            let nibble: UInt32
            switch byte {
            case 48...57: nibble = UInt32(byte - 48)          // '0'-'9'
            case 65...70: nibble = UInt32(byte - 55)          // 'A'-'F'
            case 97...102: nibble = UInt32(byte - 87)         // 'a'-'f'
            default: continue
            }
            value = (value << 4) | nibble
            digits += 1
        }
        guard digits == 6 else {
            return (196.0 / 255.0, 98.0 / 255.0, 62.0 / 255.0)
        }
        return (
            Double((value >> 16) & 0xFF) / 255.0,
            Double((value >> 8) & 0xFF) / 255.0,
            Double(value & 0xFF) / 255.0
        )
    }

    public static func relativeLuminance(hex: String) -> Double {
        let rgb = parseHexRGB(hex)
        return 0.2126 * rgb.r + 0.7152 * rgb.g + 0.0722 * rgb.b
    }
}

public enum AnimaTypography {
    public static let mastheadTitle = Font.system(size: 34, weight: .semibold, design: .serif)
    public static let heroTitle = Font.system(size: 29, weight: .semibold, design: .serif)
    public static let secondaryHeroTitle = Font.system(size: 18.5, weight: .semibold, design: .serif)
    public static let readerTitle = Font.system(size: 31, weight: .semibold, design: .serif)
    public static let cardTitle = Font.system(size: 16.5, weight: .semibold, design: .serif)
    public static let listTitle = Font.system(size: 16, weight: .semibold, design: .serif)
    public static let sectionHeading = Font.system(.title2, design: .serif, weight: .semibold)

    public static let body = Font.system(size: 13.5, weight: .regular, design: .default)
    public static let subheadline = Font.system(size: 13, weight: .medium, design: .default)
    public static let caption = Font.system(size: 12, weight: .regular, design: .default)

    public static let meta = Font.system(size: 11.5, weight: .regular).monospacedDigit()
    public static let badge = Font.system(size: 10.5, weight: .semibold)

    public static func readerHeading(level: Int) -> Font {
        switch level {
        case 1: return Font.system(.title, design: .serif, weight: .bold)
        case 2: return Font.system(.title2, design: .serif, weight: .semibold)
        default: return Font.system(.title3, design: .serif, weight: .semibold)
        }
    }

    /// Small uppercase label used for section heads and kickers (pair with `.tracking(1.4)`).
    public static let kicker = Font.system(size: 10.5, weight: .semibold)

    public static func readerProse(size: CGFloat) -> Font {
        Font.system(size: max(11, size), weight: .regular, design: .serif)
    }
}

public extension Color {
    init(hex: String) {
        let rgb = AnimaPalette.parseHexRGB(hex)
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1.0)
    }
}

public extension NewsCategory {
    /// Mid-tone used for low-opacity fills behind category labels.
    var accentColor: Color {
        switch self {
        case .all: return Color(hex: "#A39A8E")
        case .modelsAndLabs: return Color(hex: "#D9683F")
        case .research: return Color(hex: "#9A80C9")
        case .industry: return Color(hex: "#5E93B8")
        case .devOpenSource: return Color(hex: "#6FAE7F")
        case .saved: return Color(hex: "#D4A146")
        @unknown default: return Color(hex: accentHex)
        }
    }

    func accentTextColor(for scheme: ColorScheme) -> Color {
        switch (self, scheme) {
        case (.all, .dark): return Color(hex: "#E6DED3")
        case (.modelsAndLabs, .dark): return Color(hex: "#F08A62")
        case (.research, .dark): return Color(hex: "#BCA6E3")
        case (.industry, .dark): return Color(hex: "#8DBBDA")
        case (.devOpenSource, .dark): return Color(hex: "#93C9A0")
        case (.saved, .dark): return Color(hex: "#E5B85C")
        case (.all, .light): return Color(hex: "#2A2622")
        case (.modelsAndLabs, .light): return Color(hex: "#B8401C")
        case (.research, .light): return Color(hex: "#5E4394")
        case (.industry, .light): return Color(hex: "#285E80")
        case (.devOpenSource, .light): return Color(hex: "#2F7445")
        case (.saved, .light): return Color(hex: "#8A5A08")
        @unknown default:
            return Color(hex: accentHex)
        }
    }
}

// MARK: - In-App AI Brief Brand Icon Mark

@MainActor
private enum AIBriefBrandMarkAsset {
    static let image: NSImage? = {
        if let named = NSImage(named: "AIBriefBrandMark") {
            return named
        }
        if let url = Bundle.main.url(forResource: "AIBriefBrandMark", withExtension: "png"),
           let bundled = NSImage(contentsOf: url) {
            return bundled
        }
        return nil
    }()
}

public struct AnimaAppIconMark: View {
    @Environment(\.colorScheme) private var scheme
    let size: CGFloat
    let showsShadow: Bool

    public init(size: CGFloat = 34, showsShadow: Bool = false) {
        self.size = size
        self.showsShadow = showsShadow
    }

    public var body: some View {
        let cornerRadius = size * 0.24
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Group {
            if let brandImage = AIBriefBrandMarkAsset.image {
                Image(nsImage: brandImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(shape)
            } else {
                ZStack {
                    shape.fill(
                        LinearGradient(
                            colors: [Color(hex: "#162040"), Color(hex: "#0B1020")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    Text("AI")
                        .font(.system(size: size * 0.44, weight: .semibold, design: .serif))
                        .foregroundStyle(Color(hex: "#F5F2EB"))
                }
                .frame(width: size, height: size)
            }
        }
        .overlay(
            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.32), Color.white.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        )
        .accessibilityHidden(true)
    }
}

// MARK: - Publisher Monogram Badge

public struct PublisherMonogramBadge: View {
    let sourceName: String
    let brandHex: String
    let size: CGFloat

    public init(sourceName: String, brandHex: String, size: CGFloat = 20) {
        self.sourceName = sourceName
        self.brandHex = brandHex
        self.size = size
    }

    public var body: some View {
        let color = Color(hex: brandHex)
        let monogram = NewsStore.sourceMonogram(for: sourceName)
        let corner = size * 0.28
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        let isLightBackground = AnimaPalette.relativeLuminance(hex: brandHex) > 0.55
        let inkColor: Color = isLightBackground ? Color(hex: "#0A0E19") : .white

        Text(monogram)
            .font(.system(size: max(9, size * 0.46), weight: .bold, design: .rounded))
            .foregroundStyle(inkColor)
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .frame(width: size, height: size)
            .background(color, in: shape)
            .overlay(
                shape
                    .strokeBorder(Color.white.opacity(isLightBackground ? 0.35 : 0.20), lineWidth: 0.6)
            )
            .accessibilityHidden(true)
    }
}

// MARK: - Machined Opaque Chrome Surface (Specular Hairline Rim, Zero Blur, Zero Shadow)

public struct AnimaGlassSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let cornerRadius: CGFloat
    let tint: Color?
    let interactive: Bool
    let isHighlighted: Bool

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .background {
                ZStack {
                    shape.fill(AnimaPalette.elevatedSurface(scheme))
                    if let tint {
                        shape.fill(tint.opacity(0.14))
                    }
                }
            }
            .overlay {
                if isHighlighted {
                    shape
                        .strokeBorder(AnimaPalette.accentPrimary(scheme).opacity(0.6), lineWidth: 1)
                        .allowsHitTesting(false)
                } else {
                    shape
                        .strokeBorder(AnimaPalette.specularBorder(scheme), lineWidth: 0.9)
                        .allowsHitTesting(false)
                }
            }
    }
}

// MARK: - Machined Opaque Editorial Card Surface (Specular Hairline Rim, Zero Blur, Zero Shadow)

public struct AnimaEditorialCardSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let cornerRadius: CGFloat
    let isHighlighted: Bool
    let isSelected: Bool

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .background(AnimaPalette.cardSurfaceFill(scheme), in: shape)
            .overlay {
                if isSelected {
                    shape
                        .strokeBorder(AnimaPalette.accentPrimary(scheme), lineWidth: 1.5)
                        .allowsHitTesting(false)
                } else if isHighlighted {
                    shape
                        .strokeBorder(AnimaPalette.textMuted(scheme).opacity(0.55), lineWidth: 1)
                        .allowsHitTesting(false)
                } else {
                    shape
                        .strokeBorder(AnimaPalette.specularBorder(scheme), lineWidth: 0.95)
                        .allowsHitTesting(false)
                }
            }
    }
}

public struct AnimaGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    public init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        content()
    }
}

public extension View {
    func animaGlassSurface(
        cornerRadius: CGFloat = AnimaRadius.md,
        tint: Color? = nil,
        interactive: Bool = false,
        isHighlighted: Bool = false
    ) -> some View {
        modifier(
            AnimaGlassSurfaceModifier(
                cornerRadius: cornerRadius,
                tint: tint,
                interactive: interactive,
                isHighlighted: isHighlighted
            )
        )
    }

    func animaCardSurface(
        cornerRadius: CGFloat = AnimaRadius.md,
        isHighlighted: Bool = false,
        isSelected: Bool = false
    ) -> some View {
        modifier(
            AnimaEditorialCardSurfaceModifier(
                cornerRadius: cornerRadius,
                isHighlighted: isHighlighted,
                isSelected: isSelected
            )
        )
    }
}
