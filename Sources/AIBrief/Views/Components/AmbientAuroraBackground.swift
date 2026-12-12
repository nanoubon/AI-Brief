import SwiftUI

/// Static GPU-composited editorial backdrop — zero animations, zero MeshGradient, zero scroll overhead.
public struct AmbientAuroraBackground: View {
    @Environment(\.colorScheme) private var scheme
    let reduceMotion: Bool

    public init(reduceMotion: Bool = false) {
        self.reduceMotion = reduceMotion
    }

    public var body: some View {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(hex: "#13120F"), Color(hex: "#100F0E"), Color(hex: "#0D0C0B")]
                : [Color(hex: "#F7F4EE"), Color(hex: "#F3F0E8"), Color(hex: "#EDE9E0")],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
