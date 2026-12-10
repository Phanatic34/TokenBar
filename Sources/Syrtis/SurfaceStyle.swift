import AppKit
import SwiftUI

/// What the popover, the Settings window and the icon gallery are painted on:
/// the translucent glass they have always used, or one solid colour.
///
/// A solid style replaces exactly the surfaces Reduce Transparency already
/// replaces (`PopoverBackdrop`, `GlassPanelSurface`, `GlassCardBackground`),
/// with this style's colours instead of the system greys. Text keeps its
/// normal styles: every solid colour is a pair that follows the appearance, a
/// pale tint in light mode and a deep one in dark mode, so black text lands on
/// the light half and white text on the dark half, the same as the system
/// window colours.
///
/// Cards sit one step lighter than the window in both appearances, the
/// grouped-form look `ReducedTransparencySurface` uses, with a hairline edge
/// because the light pairs differ by only a few percent.
enum SurfaceStyle: String, CaseIterable, Sendable {
    case glass, gray, blue, green, purple, sand

    static let storageKey = "tokenbar.surface.style"

    /// An unknown or missing stored value is the glass look the app shipped with.
    static func stored(_ raw: String) -> SurfaceStyle {
        SurfaceStyle(rawValue: raw) ?? .glass
    }

    var isSolid: Bool { self != .glass }

    /// English is the localization key.
    var title: String {
        switch self {
        case .glass: "Glass"
        case .gray: "Gray"
        case .blue: "Blue"
        case .green: "Green"
        case .purple: "Purple"
        case .sand: "Sand"
        }
    }

    /// Window and card colours in light and dark mode, as "#rrggbb". Nil for
    /// glass.
    ///
    /// The dark halves stay under 2% relative luminance, so white text keeps
    /// the contrast it has on the system dark window. The light halves were
    /// first drawn over 80% and then taken 3% darker per channel at the
    /// user's request (pure-white cards read too bright); they stay over 70%,
    /// which is still above 15:1 for black text. The selftest checks both
    /// bounds. Gray's dark half is the system pair measured on macOS 27.0.1
    /// (`windowBackgroundColor` #1E1E1E, `underPageBackgroundColor` #282828).
    var palette: (lightWindow: String, lightCard: String, darkWindow: String, darkCard: String)? {
        switch self {
        case .glass: nil
        case .gray: ("#EFEFEF", "#F7F7F7", "#1E1E1E", "#282828")
        case .blue: ("#E0E7F1", "#F1F2F6", "#121925", "#1C2533")
        case .green: ("#DEEAE3", "#F0F3F1", "#111C16", "#1A2820")
        case .purple: ("#E6E1EF", "#F2F1F5", "#19141F", "#241D2D")
        case .sand: ("#ECE6DC", "#F5F2EE", "#1E1A14", "#2A241C")
        }
    }

    /// The window colour, nil for glass.
    var window: Color? { windowNSColor.map(Color.init(nsColor:)) }

    /// The card colour, nil for glass.
    var card: Color? { cardNSColor.map(Color.init(nsColor:)) }

    var windowNSColor: NSColor? {
        palette.map { Self.dynamic(light: Self.ns($0.lightWindow), dark: Self.ns($0.darkWindow)) }
    }

    var cardNSColor: NSColor? {
        palette.map { Self.dynamic(light: Self.ns($0.lightCard), dark: Self.ns($0.darkCard)) }
    }

    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        }
    }

    private static func ns(_ hex: String) -> NSColor {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        var value: UInt64 = 0
        Scanner(string: s).scanHexInt64(&value)
        return NSColor(
            srgbRed: CGFloat((value >> 16) & 0xff) / 255,
            green: CGFloat((value >> 8) & 0xff) / 255,
            blue: CGFloat(value & 0xff) / 255,
            alpha: 1)
    }
}

private struct SurfaceStyleKey: EnvironmentKey {
    static let defaultValue = SurfaceStyle.glass
}

extension EnvironmentValues {
    /// The chosen surface, set once at each window's root by `AppSurface` (or
    /// `GlassPanelSurface` under the macOS 27 panel) and read by the cards.
    var surfaceStyle: SurfaceStyle {
        get { self[SurfaceStyleKey.self] }
        set { self[SurfaceStyleKey.self] = newValue }
    }
}

/// A window root's backdrop and the surface style its cards read. Replaces
/// `.background(PopoverBackdrop().ignoresSafeArea())` at the three roots, so
/// one stored value is observed per window rather than once per card.
struct AppSurface: ViewModifier {
    @AppStorage(SurfaceStyle.storageKey) private var raw = SurfaceStyle.glass.rawValue

    func body(content: Content) -> some View {
        let style = SurfaceStyle.stored(raw)
        content
            .environment(\.surfaceStyle, style)
            .background(PopoverBackdrop().environment(\.surfaceStyle, style).ignoresSafeArea())
    }
}

extension View {
    func appSurface() -> some View { modifier(AppSurface()) }
}

/// The background choices as a row of swatches, for Settings and the
/// popover's quick settings. Each swatch shows its colour in the current
/// appearance; glass shows a frosted circle.
struct SurfaceStylePicker: View {
    @AppStorage(SurfaceStyle.storageKey) private var raw = SurfaceStyle.glass.rawValue

    var body: some View {
        let selected = SurfaceStyle.stored(raw)
        HStack(spacing: 10) {
            ForEach(SurfaceStyle.allCases, id: \.self) { style in
                Button {
                    raw = style.rawValue
                } label: {
                    VStack(spacing: 3) {
                        swatch(style)
                            .frame(width: 22, height: 22)
                            .overlay(
                                Circle().strokeBorder(
                                    style == selected
                                        ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.25)),
                                    lineWidth: style == selected ? 2 : 1))
                        Text(style.title.localized)
                            .font(.caption2)
                            .foregroundStyle(
                                style == selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondaryAdaptive))
                    }
                }
                .buttonStyle(.plain)
                .help(style.title.localized)
                .accessibilityLabel(style.title.localized)
                .accessibilityAddTraits(style == selected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private func swatch(_ style: SurfaceStyle) -> some View {
        if let window = style.window {
            Circle().fill(window)
        } else {
            Circle().fill(.ultraThinMaterial)
        }
    }
}
