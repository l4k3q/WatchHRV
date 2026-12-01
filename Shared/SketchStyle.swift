import SwiftUI

// MARK: - Hand-drawn design system
//
// Mirrors the app icon: a coral → peach crayon heart on warm paper (light) or
// a cream chalk heart on charcoal (dark). Every "hand-drawn" outline is built
// from a deterministic wobble, so the same seed always produces the same line
// and views never shimmer when SwiftUI redraws them.

struct SketchPalette {
    let paper: Color
    let card: Color
    let ink: Color
    let text: Color
    let coral: Color
    let peach: Color
    let sage: Color

    init(_ scheme: ColorScheme) {
        coral = Color(hex: 0xE8636C)
        peach = Color(hex: 0xF4A267)
        sage = Color(hex: 0x8DB39A)
        #if os(watchOS)
        paper = .black
        card = Color(hex: 0x1C1B21)
        ink = Color(hex: 0xF2ECE0).opacity(0.5)
        text = Color(hex: 0xF2ECE0)
        #else
        if scheme == .dark {
            paper = Color(hex: 0x17171C)
            card = Color(hex: 0x212128)
            ink = Color(hex: 0xF2ECE0).opacity(0.5)
            text = Color(hex: 0xF2ECE0)
        } else {
            paper = Color(hex: 0xFAF7F2)
            card = Color(hex: 0xFFFDFA)
            ink = Color(hex: 0xE8636C).opacity(0.5)
            text = Color(hex: 0x3B302F)
        }
        #endif
    }

    /// The icon's stroke gradient: coral at the lower left fading to peach at the upper right.
    var warm: LinearGradient {
        LinearGradient(colors: [coral, peach], startPoint: .bottomLeading, endPoint: .topTrailing)
    }

    /// Colour for a relative-load value, matching the level thresholds in StressEstimator.
    func loadColor(_ load: Int?) -> Color {
        guard let load else { return text.opacity(0.6) }
        if load > 65 { return coral }
        if load < 36 { return sage }
        return peach
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

enum Sketch {
    /// Smooth pseudo-random wobble in roughly -1...1 along arc length `t` (points).
    /// Three layered sines give a slow drift plus a little hand tremor.
    static func wobble(_ t: CGFloat, seed: CGFloat) -> CGFloat {
        sin(t * 0.045 + seed * 1.3) * 0.6
            + sin(t * 0.11 + seed * 2.9) * 0.3
            + sin(t * 0.23 + seed * 5.1) * 0.1
    }

    static let round = StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
}

// MARK: - Shapes

/// A rounded rectangle traced by hand: the outline wobbles slightly and the
/// end of the stroke overshoots its start, like a pencil that didn't quite stop.
struct SketchRect: Shape {
    var cornerRadius: CGFloat = 16
    var seed: CGFloat = 1
    var amplitude: CGFloat = 1.5
    var overshoot: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        let outline = RoundedOutline(rect: rect.insetBy(dx: amplitude, dy: amplitude),
                                     radius: cornerRadius)
        guard outline.length > 0 else { return Path() }
        let start = (seed * 37).truncatingRemainder(dividingBy: outline.length)
        let total = outline.length + overshoot
        let step: CGFloat = 5
        var path = Path()
        var s: CGFloat = 0
        while s <= total {
            let (point, normal) = outline.sample(start + s)
            let d = Sketch.wobble(s, seed: seed) * amplitude
            let q = CGPoint(x: point.x + normal.dx * d, y: point.y + normal.dy * d)
            if s == 0 { path.move(to: q) } else { path.addLine(to: q) }
            s += step
        }
        return path
    }
}

/// Arc-length parametrisation of a rounded rectangle, clockwise from the top-left
/// end of the top edge. Returns the point and its outward normal.
private struct RoundedOutline {
    let rect: CGRect
    let r: CGFloat
    let edgeW: CGFloat
    let edgeH: CGFloat
    let arc: CGFloat
    let length: CGFloat

    init(rect: CGRect, radius: CGFloat) {
        self.rect = rect
        r = max(0, min(radius, rect.width / 2, rect.height / 2))
        edgeW = max(0, rect.width - 2 * r)
        edgeH = max(0, rect.height - 2 * r)
        arc = .pi * r / 2
        length = 2 * edgeW + 2 * edgeH + 4 * arc
    }

    func sample(_ raw: CGFloat) -> (CGPoint, CGVector) {
        var s = raw.truncatingRemainder(dividingBy: length)
        if s < 0 { s += length }
        let (minX, minY, maxX, maxY) = (rect.minX, rect.minY, rect.maxX, rect.maxY)

        func corner(_ cx: CGFloat, _ cy: CGFloat, _ from: CGFloat, _ along: CGFloat) -> (CGPoint, CGVector) {
            let a = from + (arc > 0 ? along / arc : 0) * .pi / 2
            return (CGPoint(x: cx + r * cos(a), y: cy + r * sin(a)), CGVector(dx: cos(a), dy: sin(a)))
        }

        if s < edgeW { return (CGPoint(x: minX + r + s, y: minY), CGVector(dx: 0, dy: -1)) }
        s -= edgeW
        if s < arc { return corner(maxX - r, minY + r, -.pi / 2, s) }
        s -= arc
        if s < edgeH { return (CGPoint(x: maxX, y: minY + r + s), CGVector(dx: 1, dy: 0)) }
        s -= edgeH
        if s < arc { return corner(maxX - r, maxY - r, 0, s) }
        s -= arc
        if s < edgeW { return (CGPoint(x: maxX - r - s, y: maxY), CGVector(dx: 0, dy: 1)) }
        s -= edgeW
        if s < arc { return corner(minX + r, maxY - r, .pi / 2, s) }
        s -= arc
        if s < edgeH { return (CGPoint(x: minX, y: maxY - r - s), CGVector(dx: -1, dy: 0)) }
        s -= edgeH
        return corner(minX + r, minY + r, .pi, min(s, arc))
    }
}

/// A slightly uneven circle starting at 12 o'clock, so it can be trimmed as a gauge.
struct SketchCircle: Shape {
    var seed: CGFloat = 1
    var amplitude: CGFloat = 1.5
    /// Extra sweep past a full turn, in radians, for the overlapping pencil end.
    var overshoot: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2 - amplitude
        guard radius > 0 else { return Path() }
        let sweep = 2 * .pi + overshoot
        let steps = max(24, Int(radius * sweep / 4))
        var path = Path()
        for i in 0...steps {
            let t = sweep * CGFloat(i) / CGFloat(steps)
            let a = -.pi / 2 + t
            let rr = radius + Sketch.wobble(radius * t, seed: seed) * amplitude
            let p = CGPoint(x: c.x + rr * cos(a), y: c.y + rr * sin(a))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }
}

/// A loose hand-drawn underline across the full width of its frame.
struct SketchUnderline: Shape {
    var seed: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        let steps = max(8, Int(rect.width / 4))
        var path = Path()
        for i in 0...steps {
            let x = rect.minX + rect.width * CGFloat(i) / CGFloat(steps)
            // Rise slightly toward the end, the way a quick underline drifts.
            let drift = -CGFloat(i) / CGFloat(steps) * rect.height * 0.3
            let y = rect.midY + drift + Sketch.wobble(x * 2.2, seed: seed) * rect.height * 0.35
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        return path
    }
}

/// The heart outline from the app icon.
struct HeartShape: Shape {
    func path(in r: CGRect) -> Path {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height)
        }
        var p = Path()
        p.move(to: pt(0.50, 0.24))
        p.addCurve(to: pt(0.06, 0.33), control1: pt(0.38, 0.03), control2: pt(0.08, 0.06))
        p.addCurve(to: pt(0.50, 0.92), control1: pt(0.04, 0.58), control2: pt(0.32, 0.76))
        p.addCurve(to: pt(0.94, 0.33), control1: pt(0.68, 0.76), control2: pt(0.96, 0.58))
        p.addCurve(to: pt(0.50, 0.24), control1: pt(0.92, 0.06), control2: pt(0.62, 0.03))
        return p
    }
}

/// The ECG pulse that sits inside the icon's heart.
struct PulseShape: Shape {
    func path(in r: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)] = [
            (0.26, 0.54), (0.41, 0.54), (0.50, 0.40), (0.55, 0.66), (0.61, 0.52), (0.74, 0.53)
        ]
        var p = Path()
        for (i, (x, y)) in points.enumerated() {
            let q = CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        return p
    }
}

// MARK: - Components

/// The app icon redrawn in SwiftUI, for headers.
struct HeartPulseLogo: View {
    var size: CGFloat = 28
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = SketchPalette(scheme)
        ZStack {
            HeartShape()
                .stroke(palette.warm, style: StrokeStyle(lineWidth: size * 0.08,
                                                         lineCap: .round, lineJoin: .round))
            PulseShape()
                .stroke(palette.coral, style: StrokeStyle(lineWidth: size * 0.06,
                                                          lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Section title with a coloured icon and a crayon underline.
struct SketchHeading: View {
    let title: String
    let systemImage: String
    var seed: CGFloat = 1
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = SketchPalette(scheme)
        HStack(spacing: 6) {
            Image(systemName: systemImage).foregroundStyle(palette.coral)
            Text(title)
        }
        .font(.headline)
        .padding(.bottom, 5)
        .overlay(alignment: .bottom) {
            SketchUnderline(seed: seed)
                .stroke(palette.warm.opacity(0.7),
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .frame(height: 5)
                .offset(y: 2)
        }
    }
}

/// Paper card with a doubled pencil outline.
struct SketchCard: ViewModifier {
    var seed: CGFloat
    var padding: CGFloat
    var cornerRadius: CGFloat
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let palette = SketchPalette(scheme)
        content
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(palette.card))
            .overlay {
                ZStack {
                    SketchRect(cornerRadius: cornerRadius, seed: seed)
                        .stroke(palette.ink, style: Sketch.round)
                    SketchRect(cornerRadius: cornerRadius, seed: seed + 11, amplitude: 1.1, overshoot: 6)
                        .stroke(palette.ink.opacity(0.45),
                                style: StrokeStyle(lineWidth: 0.8, lineCap: .round, lineJoin: .round))
                }
                .allowsHitTesting(false)
            }
    }
}

extension View {
    func sketchCard(seed: CGFloat, padding: CGFloat = 12, cornerRadius: CGFloat = 16) -> some View {
        modifier(SketchCard(seed: seed, padding: padding, cornerRadius: cornerRadius))
    }
}

/// Hand-drawn gauge for the 0–100 relative-load score.
struct SketchGauge: View {
    let value: Int?
    var diameter: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = SketchPalette(scheme)
        let ring = max(6, diameter * 0.065)
        ZStack {
            SketchCircle(seed: 2, overshoot: 0.35)
                .stroke(palette.ink, style: Sketch.round)
            SketchCircle(seed: 9, amplitude: 1.1, overshoot: 0.2)
                .stroke(palette.ink.opacity(0.4),
                        style: StrokeStyle(lineWidth: 0.8, lineCap: .round, lineJoin: .round))
            SketchCircle(seed: 4, amplitude: 1.2)
                .trim(from: 0, to: CGFloat(min(100, max(0, value ?? 0))) / 100)
                .stroke(palette.warm, style: StrokeStyle(lineWidth: ring, lineCap: .round, lineJoin: .round))
                .padding(ring)
                .animation(.easeOut(duration: 0.8), value: value)
            VStack(spacing: 0) {
                Text(value.map(String.init) ?? "--")
                    .font(.system(size: diameter * 0.3, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(palette.loadColor(value))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("/ 100")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(ring * 2)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("生理负荷")
        .accessibilityValue(value.map { "\($0) / 100" } ?? "暂无评分")
    }
}

/// Pill button with a wobbly crayon outline and a soft wash fill.
struct SketchButtonStyle: ButtonStyle {
    var seed: CGFloat = 3
    var fullWidth = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let palette = SketchPalette(scheme)
        let shape = SketchRect(cornerRadius: 22, seed: seed, amplitude: 1.2, overshoot: 10)
        configuration.label
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(palette.coral)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(palette.coral.opacity(configuration.isPressed ? 0.24 : 0.12)))
            .overlay(shape.stroke(palette.warm,
                                  style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)))
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
