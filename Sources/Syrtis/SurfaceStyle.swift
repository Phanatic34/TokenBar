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

    /// The window colour at the palette's own brightness, nil for glass.
    var window: Color? { window(brightness: SurfaceBrightness.neutral) }

    /// The card colour at the palette's own brightness, nil for glass.
    var card: Color? { card(brightness: SurfaceBrightness.neutral) }

    func window(brightness: Double) -> Color? {
        windowNSColor(brightness: brightness).map(Color.init(nsColor:))
    }

    func card(brightness: Double) -> Color? {
        cardNSColor(brightness: brightness).map(Color.init(nsColor:))
    }

    var windowNSColor: NSColor? { windowNSColor(brightness: SurfaceBrightness.neutral) }

    var cardNSColor: NSColor? { cardNSColor(brightness: SurfaceBrightness.neutral) }

    func windowNSColor(brightness: Double) -> NSColor? {
        palette.map {
            Self.dynamic(
                light: Self.adjusted(Self.ns($0.lightWindow), brightness: brightness),
                dark: Self.adjusted(Self.ns($0.darkWindow), brightness: brightness))
        }
    }

    func cardNSColor(brightness: Double) -> NSColor? {
        palette.map {
            Self.dynamic(
                light: Self.adjusted(Self.ns($0.lightCard), brightness: brightness),
                dark: Self.adjusted(Self.ns($0.darkCard), brightness: brightness))
        }
    }

    /// The brightness slider's reach. Below the middle every channel is
    /// scaled toward black, by up to `darkenMax` at the left end; above it
    /// every channel moves toward white, by up to `lightenMax` at the right
    /// end. Both moves keep the card lighter than the window. The ends are
    /// set so text keeps at least 7:1 contrast: black text on the darkest
    /// light-mode colour, white text on the lightest dark-mode colour. The
    /// selftest checks both.
    static let darkenMax = 0.3
    static let lightenMax = 0.2

    static func adjusted(_ color: NSColor, brightness: Double) -> NSColor {
        let offset = (SurfaceBrightness.clamp(brightness) - SurfaceBrightness.neutral) * 2
        guard offset != 0, let c = color.usingColorSpace(.sRGB) else { return color }
        func channel(_ v: CGFloat) -> CGFloat {
            offset < 0
                ? v * CGFloat(1 + offset * darkenMax)
                : v + (1 - v) * CGFloat(offset * lightenMax)
        }
        return NSColor(
            srgbRed: channel(c.redComponent), green: channel(c.greenComponent),
            blue: channel(c.blueComponent), alpha: c.alphaComponent)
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

private struct SurfaceBrightnessKey: EnvironmentKey {
    static let defaultValue = SurfaceBrightness.neutral
}

extension EnvironmentValues {
    /// The chosen surface, set once at each window's root by `AppSurface` (or
    /// `GlassPanelSurface` under the macOS 27 panel) and read by the cards.
    var surfaceStyle: SurfaceStyle {
        get { self[SurfaceStyleKey.self] }
        set { self[SurfaceStyleKey.self] = newValue }
    }

    /// The brightness slider's value, handed down beside `surfaceStyle`.
    var surfaceBrightness: Double {
        get { self[SurfaceBrightnessKey.self] }
        set { self[SurfaceBrightnessKey.self] = newValue }
    }
}

/// The solid background's brightness, 0...1, with the palette's own colour
/// in the middle. Like `GlassTint`, the slider moves this in-memory value and
/// the default is written once, `saveDelay` after the last change: a write
/// per slider step wakes every `didChangeNotification` observer on the main
/// thread (#498).
@MainActor
final class SurfaceBrightness: ObservableObject {
    static let shared = SurfaceBrightness()
    nonisolated static let storageKey = "tokenbar.surface.brightness"
    nonisolated static let neutral = 0.5
    static let saveDelay: TimeInterval = 0.5

    @Published var value: Double {
        didSet { scheduleSave() }
    }
    private var pendingSave: DispatchWorkItem?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        value = Self.stored(defaults)
    }

    /// The stored value, clamped; missing or not a number is the middle.
    nonisolated static func stored(_ defaults: UserDefaults) -> Double {
        clamp(defaults.object(forKey: storageKey) as? Double ?? neutral)
    }

    nonisolated static func clamp(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : neutral
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let raw = value
        let defaults = self.defaults
        let save = DispatchWorkItem { defaults.set(raw, forKey: Self.storageKey) }
        pendingSave = save
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveDelay, execute: save)
    }
}

/// A window root's backdrop and the surface style its cards read. Replaces
/// `.background(PopoverBackdrop().ignoresSafeArea())` at the three roots, so
/// one stored value is observed per window rather than once per card.
struct AppSurface: ViewModifier {
    @AppStorage(SurfaceStyle.storageKey) private var raw = SurfaceStyle.glass.rawValue
    @ObservedObject private var brightness = SurfaceBrightness.shared

    func body(content: Content) -> some View {
        let style = SurfaceStyle.stored(raw)
        content
            .environment(\.surfaceStyle, style)
            .environment(\.surfaceBrightness, brightness.value)
            .background(
                PopoverBackdrop()
                    .environment(\.surfaceStyle, style)
                    .environment(\.surfaceBrightness, brightness.value)
                    .ignoresSafeArea())
    }
}

/// The brightness slider for a solid background, drawn like the system's
/// display brightness control: a small sun on the dim end, a large one on
/// the bright end. "Reset" appears once it leaves the middle, because the
/// middle is hard to hit again by dragging.
struct SurfaceBrightnessSlider: View {
    @ObservedObject private var brightness = SurfaceBrightness.shared

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sun.min")
                .foregroundStyle(.secondaryAdaptive)
            Slider(value: $brightness.value, in: 0...1)
                .controlSize(.small)
                .accessibilityLabel("Brightness".localized)
            Image(systemName: "sun.max")
                .foregroundStyle(.secondaryAdaptive)
            if abs(brightness.value - SurfaceBrightness.neutral) > 0.005 {
                Button("Reset".localized) { brightness.value = SurfaceBrightness.neutral }
                    .controlSize(.mini)
                    .buttonStyle(.plain)
                    .font(.caption2)
                    .foregroundStyle(.tint)
            }
        }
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
