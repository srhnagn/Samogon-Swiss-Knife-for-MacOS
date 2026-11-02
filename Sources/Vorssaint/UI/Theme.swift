// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Shared look & feel: brand colors, card styling and the brand mark.
enum Theme {
    /// Pitch-black (#000000) background behind the Samogon brand mark and notch surfaces.
    static let spaceGradient = LinearGradient(
        colors: [Color(red: 0.02, green: 0.02, blue: 0.03),
                 Color.black,
                 Color.black],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

enum PanelMetricColor {
    static func green(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color(red: 0.00, green: 0.44, blue: 0.18) : .green
    }

    static func cyan(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color(red: 0.00, green: 0.43, blue: 0.54) : .cyan
    }

    static func mint(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color(red: 0.00, green: 0.44, blue: 0.40) : .mint
    }

    static func yellow(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color(red: 0.56, green: 0.36, blue: 0.00) : .yellow
    }

    static func red(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color(red: 0.68, green: 0.08, blue: 0.10) : .red
    }

    static func orange(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color(red: 0.68, green: 0.30, blue: 0.00) : .orange
    }

    static func pink(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color(red: 0.68, green: 0.06, blue: 0.34) : .pink
    }
}

private struct NotchPresentationKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var notchPresentation: Bool {
        get { self[NotchPresentationKey.self] }
        set { self[NotchPresentationKey.self] = newValue }
    }
}

enum PanelSurface {
    /// Whether the menu popover hosts the panel across its whole balloon, so the
    /// panel's own surface can reach the arrow (#1030). Only macOS 26 lays the
    /// content out that way. On macOS 15, `hasFullSizeContent` publishes the
    /// full-size safe area but leaves the view at its content size in the frame's
    /// lower-left corner: the popover grows by that safe area, the panel sits off
    /// center, and a band of system material shows along the top and right edges.
    static var popoverHostsFullSizeContent: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    static func baseFill(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color.white.opacity(0.68) : Color.black.opacity(0.86)
    }

    static func cardFill(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color.white.opacity(0.38) : Color.white.opacity(0.045)
    }

    static func controlFill(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color.black.opacity(0.055) : Color.white.opacity(0.065)
    }

    /// Raised contrast is asked for by someone who cannot see a hairline at a
    /// tenth of an opacity, so the outlines that separate one card from the
    /// next are the ones that answer. A panel is rebuilt every time it opens,
    /// which is when a change to this setting shows.
    static func border(for scheme: ColorScheme) -> Color {
        let raised = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        return scheme == .light
            ? Color.black.opacity(raised ? 0.24 : 0.09)
            : Color.white.opacity(raised ? 0.28 : 0.11)
    }

    /// A control that sits ON a glass surface rather than in it: the system's
    /// own round toggles read as physical because they are lighter than what
    /// is behind them and carry their own shadow.
    static func raisedFill(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color.white.opacity(0.88) : Color.white.opacity(0.14)
    }

    static func raisedBorder(for scheme: ColorScheme) -> Color {
        let raised = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        return scheme == .light
            ? Color.black.opacity(raised ? 0.22 : 0.07)
            : Color.white.opacity(raised ? 0.32 : 0.16)
    }

    static func raisedShadow(for scheme: ColorScheme) -> Color {
        scheme == .light ? Color.black.opacity(0.14) : Color.black.opacity(0.38)
    }

    /// The lit edge of a glass surface: bright where the light comes from,
    /// gone by the bottom. Without it a translucent panel reads as paper.
    static func rimHighlight(for scheme: ColorScheme) -> LinearGradient {
        LinearGradient(colors: [Color.white.opacity(scheme == .light ? 0.95 : 0.30),
                                Color.white.opacity(scheme == .light ? 0.12 : 0.04)],
                       startPoint: .top,
                       endPoint: .bottom)
    }
}

func sectionTitle(_ text: String) -> some View {
    Text(text.uppercased())
        .font(.system(size: 10, weight: .semibold))
        .kerning(0.5)
        .foregroundStyle(.secondary)
}

extension View {
    /// The rounded card background used by every panel section. A card
    /// holding a list of rows is not padded: each row brings its own insets,
    /// so hover highlights and separators can reach the card's edges.
    func panelCard(interactive: Bool = true, padded: Bool = true) -> some View {
        modifier(PanelCardModifier(interactive: interactive, padded: padded))
    }

    /// A restrained glass base where the popover hosts full-size content.
    /// Inset content uses the popover's native material; see PanelGlassSurface.
    func panelGlassSurface() -> some View {
        background(PanelGlassSurface())
    }
}

private struct PanelCardModifier: ViewModifier {
    var interactive: Bool
    var padded = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.notchPresentation) private var notchPresentation

    func body(content: Content) -> some View {
        if notchPresentation {
            content.padding(padded ? 12 : 0).modifier(NotchControlSurface(cornerRadius: 18, interactive: interactive))
        } else {
        content
            .padding(padded ? 10 : 0)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(PanelSurface.cardFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(PanelSurface.border(for: colorScheme), lineWidth: 0.7)
            )
        }
    }
}

private struct PanelGlassSurface: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.notchPresentation) private var notchPresentation
    @Environment(\.notchGlassSurface) private var notchGlassSurface
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage(DefaultsKey.liquidGlassEnabled) private var liquidGlassEnabled = false

    var body: some View {
        // AppKit hands the hosted panel a safe area for the popover's border and
        // arrow, so a surface that stopped at the panel would leave the tip in the
        // plain system material. The panel content keeps that inset and never sits
        // under the arrow; only this background bleeds into it. The popover clips
        // it to its own balloon, so the surface is a plain rectangle: rounding would
        // expose the system material at the corners, while stroking would duplicate
        // the outline AppKit already draws. Before macOS 26, inset content uses
        // the native popover material alone: a separate rounded card cannot
        // follow the balloon's corners and leaves a second outline (#2225).
        if notchPresentation {
            Rectangle().fill(notchGlassSurface ? Color.clear : .black)
        } else if PanelSurface.popoverHostsFullSizeContent {
            surface.ignoresSafeArea()
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private var surface: some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *), liquidGlassEnabled, !reduceTransparency {
            Rectangle()
                .fill(Color.clear)
                .glassEffect(.regular, in: Rectangle())
                .overlay(
                    Rectangle()
                        .fill(PanelSurface.baseFill(for: colorScheme).opacity(colorScheme == .light ? 0.35 : 0.45))
                )
        } else {
            standardSurface
        }
#else
        standardSurface
#endif
    }

    @ViewBuilder
    private var standardSurface: some View {
        Rectangle()
            .fill(.regularMaterial)
            .overlay(Rectangle().fill(PanelSurface.baseFill(for: colorScheme)))
    }
}

func appDelegate() -> AppDelegate? {
    NSApp.delegate as? AppDelegate
}

/// Samogon Native Vector Brand Mark (Distilled Spirit Drop & Inner Flame).
struct SamogonLogoMarkView: View {
    var size: CGFloat = 28
    var showBackground: Bool = true

    var body: some View {
        ZStack {
            if showBackground {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.04, green: 0.04, blue: 0.05),
                                Color.black
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        .white.opacity(0.22),
                                        Color(red: 0.20, green: 0.84, blue: 0.48).opacity(0.35),
                                        Color(red: 1.00, green: 0.62, blue: 0.04).opacity(0.28)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: max(0.8, size * 0.035)
                            )
                    )
            }

            Canvas { ctx, canvasSize in
                let w = canvasSize.width
                let h = canvasSize.height

                var outerDrop = Path()
                outerDrop.move(to: CGPoint(x: w * 0.50, y: h * 0.11))
                outerDrop.addCurve(
                    to: CGPoint(x: w * 0.80, y: h * 0.63),
                    control1: CGPoint(x: w * 0.67, y: h * 0.30),
                    control2: CGPoint(x: w * 0.80, y: h * 0.49)
                )
                outerDrop.addCurve(
                    to: CGPoint(x: w * 0.50, y: h * 0.88),
                    control1: CGPoint(x: w * 0.80, y: h * 0.78),
                    control2: CGPoint(x: w * 0.66, y: h * 0.88)
                )
                outerDrop.addCurve(
                    to: CGPoint(x: w * 0.20, y: h * 0.63),
                    control1: CGPoint(x: w * 0.34, y: h * 0.88),
                    control2: CGPoint(x: w * 0.20, y: h * 0.78)
                )
                outerDrop.addCurve(
                    to: CGPoint(x: w * 0.50, y: h * 0.11),
                    control1: CGPoint(x: w * 0.20, y: h * 0.49),
                    control2: CGPoint(x: w * 0.33, y: h * 0.30)
                )
                outerDrop.closeSubpath()

                ctx.fill(
                    outerDrop,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 0.20, green: 0.93, blue: 0.65),
                            Color(red: 0.08, green: 0.78, blue: 0.90),
                            Color(red: 1.00, green: 0.62, blue: 0.12)
                        ]),
                        startPoint: CGPoint(x: w * 0.28, y: h * 0.14),
                        endPoint: CGPoint(x: w * 0.72, y: h * 0.86)
                    )
                )

                var innerFlame = Path()
                innerFlame.move(to: CGPoint(x: w * 0.50, y: h * 0.36))
                innerFlame.addCurve(
                    to: CGPoint(x: w * 0.66, y: h * 0.65),
                    control1: CGPoint(x: w * 0.59, y: h * 0.47),
                    control2: CGPoint(x: w * 0.66, y: h * 0.56)
                )
                innerFlame.addCurve(
                    to: CGPoint(x: w * 0.50, y: h * 0.81),
                    control1: CGPoint(x: w * 0.66, y: h * 0.75),
                    control2: CGPoint(x: w * 0.59, y: h * 0.81)
                )
                innerFlame.addCurve(
                    to: CGPoint(x: w * 0.34, y: h * 0.65),
                    control1: CGPoint(x: w * 0.41, y: h * 0.81),
                    control2: CGPoint(x: w * 0.34, y: h * 0.75)
                )
                innerFlame.addCurve(
                    to: CGPoint(x: w * 0.50, y: h * 0.36),
                    control1: CGPoint(x: w * 0.34, y: h * 0.56),
                    control2: CGPoint(x: w * 0.41, y: h * 0.47)
                )
                innerFlame.closeSubpath()

                ctx.fill(
                    innerFlame,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color.black.opacity(0.88),
                            Color(red: 0.04, green: 0.05, blue: 0.08).opacity(0.94)
                        ]),
                        startPoint: CGPoint(x: w * 0.50, y: h * 0.36),
                        endPoint: CGPoint(x: w * 0.50, y: h * 0.81)
                    )
                )

                var coreSpark = Path()
                coreSpark.move(to: CGPoint(x: w * 0.50, y: h * 0.51))
                coreSpark.addCurve(
                    to: CGPoint(x: w * 0.58, y: h * 0.67),
                    control1: CGPoint(x: w * 0.55, y: h * 0.58),
                    control2: CGPoint(x: w * 0.58, y: h * 0.62)
                )
                coreSpark.addCurve(
                    to: CGPoint(x: w * 0.50, y: h * 0.75),
                    control1: CGPoint(x: w * 0.58, y: h * 0.72),
                    control2: CGPoint(x: w * 0.54, y: h * 0.75)
                )
                coreSpark.addCurve(
                    to: CGPoint(x: w * 0.42, y: h * 0.67),
                    control1: CGPoint(x: w * 0.46, y: h * 0.75),
                    control2: CGPoint(x: w * 0.42, y: h * 0.72)
                )
                coreSpark.addCurve(
                    to: CGPoint(x: w * 0.50, y: h * 0.51),
                    control1: CGPoint(x: w * 0.42, y: h * 0.62),
                    control2: CGPoint(x: w * 0.45, y: h * 0.58)
                )
                coreSpark.closeSubpath()

                ctx.fill(
                    coreSpark,
                    with: .linearGradient(
                        Gradient(colors: [
                            .white,
                            Color(red: 1.00, green: 0.78, blue: 0.22),
                            Color(red: 1.00, green: 0.50, blue: 0.06)
                        ]),
                        startPoint: CGPoint(x: w * 0.50, y: h * 0.51),
                        endPoint: CGPoint(x: w * 0.50, y: h * 0.75)
                    )
                )

                ctx.stroke(
                    outerDrop,
                    with: .linearGradient(
                        Gradient(colors: [
                            .white.opacity(0.65),
                            .white.opacity(0.12)
                        ]),
                        startPoint: CGPoint(x: w * 0.30, y: h * 0.12),
                        endPoint: CGPoint(x: w * 0.70, y: h * 0.85)
                    ),
                    lineWidth: max(0.7, size * 0.028)
                )
            }
            .padding(showBackground ? size * 0.08 : 0)
        }
        .frame(width: size, height: size)
    }
}

/// The official Samogon mark.
struct BrandMark: View {
    var width: CGFloat
    var tint: Color = .white

    var body: some View {
        SamogonLogoMarkView(size: width, showBackground: false)
    }
}

struct DiscordMark: View {
    var width: CGFloat

    private static let mark: NSImage? = {
        guard let url = Bundle.main.url(forResource: "discord-symbol",
                                        withExtension: "svg",
                                        subdirectory: "Images") else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        if let mark = Self.mark {
            Image(nsImage: mark)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: width)
        }
    }
}

/// Squircle badge with the Samogon mark on pitch-black — the app's face in the
/// About tab and onboarding.
struct BrandBadge: View {
    var size: CGFloat

    var body: some View {
        SamogonLogoMarkView(size: size, showBackground: true)
    }
}
