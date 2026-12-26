//
//  GlassTheme+SwiftUI.swift
//
//  The themes' light: in the pane, and on the rim. See GlassTheme.swift.
//

import AppKit
import SwiftUI

/// What a theme lays in the glass, over the cap and under the camera's
/// black and everything the panel shows.
struct GlassThemePane: View {
    var theme: GlassTheme
    var colors: [Color]
    var progress: Double

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let turn = min(progress, 1.2) - 1
            ZStack {
                switch theme {
                case .stained:
                    LinearGradient(colors: [tint(0, 0.10), tint(1, 0.13), tint(2, 0.11)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .opacity(0.72)
                    dusk
                    pool(tint(1, 0.30), 0.42, width: w * 1.2, height: h * 1.3).position(x: w * (0.62 + turn), y: h * 1.12)
                case .ink:
                    dusk
                }
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .allowsHitTesting(false)
    }

    private var dusk: some View {
        let (depth, reach) = theme.dusk
        return LinearGradient(stops: (0...24).map { i in
            let t = Double(i) / 24, u = min(t / reach, 1)
            return .init(color: .black.opacity(depth * (1 - u * u * (3 - 2 * u))), location: t)
        }, startPoint: .top, endPoint: .bottom)
    }

    private func tint(_ i: Int, _ luminance: Double) -> Color { GlassThemeInk.color(i, of: colors, luminance: luminance) }

    private func pool(_ color: Color, _ peak: Double, width: CGFloat, height: CGFloat) -> some View {
        let stops = (0...16).map { i -> Gradient.Stop in
            let r = Double(i) / 16
            return .init(color: color.opacity(peak * (exp(-3.2 * r * r) - exp(-3.2)) / (1 - exp(-3.2))), location: r)
        }
        return EllipticalGradient(stops: stops, center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
            .frame(width: width, height: height)
    }
}

/// What a theme draws along the outline. Fades out toward the top on the
/// notch, as Mu's does.
struct GlassThemeEdge: View {
    var theme: GlassTheme
    var shape: NotchShape
    var colors: [Color]
    var lift: Double

    var body: some View {
        ZStack {
            switch theme {
            case .stained:
                line(along([0.42, 0.55, 0.42]), 2.4, 0.95)
                glow(along([0.30, 0.34, 0.30]), 14, 0.5)
            case .ink:
                // Only where there is glass to have an edge: low down.
                line(.white, 1.6, 0.55).mask { LinearGradient(colors: [.clear, .clear, .white], startPoint: .top, endPoint: .bottom) }
            }
        }
        .clipShape(shape)
        .mask {
            VStack(spacing: 0) {
                LinearGradient(stops: [.init(color: .white.opacity(lift), location: 0), .init(color: .white.opacity(lift), location: 0.25), .init(color: .white, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 76)
                Color.white
            }
        }
        .allowsHitTesting(false)
    }

    private func line(_ style: some ShapeStyle, _ width: CGFloat, _ opacity: Double) -> some View {
        shape.stroke(style, lineWidth: width).opacity(opacity)
    }

    private func glow(_ style: some ShapeStyle, _ width: CGFloat, _ opacity: Double) -> some View {
        shape.stroke(style, lineWidth: width).blur(radius: width / 4).opacity(opacity)
    }

    private func along(_ luminances: [Double]) -> LinearGradient {
        LinearGradient(colors: luminances.enumerated().map { GlassThemeInk.color($0, of: colors, luminance: $1) }, startPoint: .leading, endPoint: .trailing)
    }
}

/// A cover's colour brought to a given brightness, so a pale cover can't
/// wash out white text and a dark one still shows. With no cover, blue and
/// teal, as on Mu's rim.
@MainActor
enum GlassThemeInk {
    static func color(_ i: Int, of colors: [Color], luminance target: Double) -> Color {
        let fallback = [(0.30, 0.52, 0.98), (0.36, 0.72, 0.90), (0.20, 0.66, 0.60)][i % 3]
        var rgb = [fallback.0, fallback.1, fallback.2]
        if !colors.isEmpty, let c = NSColor(colors[min(i, colors.count - 1)]).usingColorSpace(.sRGB) {
            rgb = [c.redComponent, c.greenComponent, c.blueComponent].map(Double.init)
        }
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        func encoded(_ l: Double) -> Double { l <= 0.0031308 ? l * 12.92 : 1.055 * pow(l, 1 / 2.4) - 0.055 }
        var l = rgb.map { max(linear($0), 0.0005) }
        func luminance() -> Double { 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2] }
        let k = target / luminance()
        l = l.map { $0 * k }
        // Too bright for its hue: the rest of the way toward white.
        if let top = l.max(), top > 1 {
            l = l.map { $0 / top }
            let have = luminance(), t = min(max((target - have) / max(1 - have, 0.001), 0), 1)
            l = l.map { $0 + (1 - $0) * t }
        }
        return Color(.sRGB, red: encoded(l[0]), green: encoded(l[1]), blue: encoded(l[2]))
    }
}
