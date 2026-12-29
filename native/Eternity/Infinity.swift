import SwiftUI

// Podpis appky: ležaté nekonečno z kovových dílků, uříznuté pravým okrajem displeje.
// Vystouplé je to, co dnes zbývá. Co sníš, zapadne do drážky.

/// Střední čára stuhy. Počátek souřadnic je křížení, délka `s` běží po stuze:
/// s = 0 spodní průchod křížením, s = length horní průchod.
struct InfinityShape {
    let r: Double
    let d: Double
    let width: Double
    let start: Double
    let end: Double
    private let t: Double
    private let b: Double
    let length: Double

    /// `right` = kolik bodů je od křížení k okraji displeje
    init(r: Double, d: Double, width: Double, right: Double) {
        self.r = r; self.d = d; self.width = width
        t = (d * d - r * r).squareRoot()
        b = acos(r / d)
        length = 2 * t + r * (2 * .pi - 2 * b)
        var extra = 0.0
        while extra < t + r * 2.6, Self.point(-extra, 0, r, d, t, b, length).x < right + width { extra += 1 }
        start = -extra
        end = length + extra
    }

    func point(_ s: Double, _ q: Double = 0) -> CGPoint { Self.point(s, q, r, d, t, b, length) }

    private static func point(_ s: Double, _ q: Double, _ r: Double, _ d: Double, _ t: Double, _ b: Double, _ length: Double) -> CGPoint {
        let ca = t / d, sa = r / d
        if s < -t {
            let a = Double.pi - b - (-s - t) / r
            return CGPoint(x: d + (r - q) * cos(a), y: (r - q) * sin(a))
        }
        if s <= t { return CGPoint(x: -s * ca + sa * q, y: -s * sa - ca * q) }
        if s < length - t {
            let a = -b - (s - t) / r
            return CGPoint(x: -d + (r + q) * cos(a), y: (r + q) * sin(a))
        }
        let u = s - length
        if u <= t { return CGPoint(x: u * ca + sa * q, y: -u * sa + ca * q) }
        let a = -(Double.pi - b) + (u - t) / r
        return CGPoint(x: d + (r - q) * cos(a), y: (r - q) * sin(a))
    }

    func path(_ a: Double, _ e: Double, _ q: Double = 0) -> Path {
        var p = Path()
        let n = max(2, Int(((e - a) / 2.5).rounded(.up)))
        for i in 0...n {
            let v = point(a + (e - a) * Double(i) / Double(n), q)
            if i == 0 { p.move(to: v) } else { p.addLine(to: v) }
        }
        return p
    }
}

struct InfinityFrame {
    /// kolik dílků už je snědeno (i část dílku)
    var eaten = 0.0
    var lifts: [Double] = []
    var tiltX = 0.0
    var tiltY = 0.0
    var light = 0.0
}

final class InfinityEngine {
    static let count = 10

    private struct Spring {
        var x: Double
        var v = 0.0
        var to: Double
        mutating func step(_ dt: Double, _ k: Double, _ c: Double) { v += (k * (to - x) - c * v) * dt; x += v * dt }
    }

    private var eaten = Spring(x: 0, to: 0)
    private var lifts = (0..<InfinityEngine.count).map { _ in Spring(x: 0, to: 0) }
    private var due: [Double?] = Array(repeating: nil, count: InfinityEngine.count)
    private var clock = 0.0
    private var pulseAt = -100.0
    private var opened = false
    private var base: (x: Double, z: Double)?
    private var lean = (x: 0.0, y: 0.0)

    func set(_ fraction: Double) {
        let to = min(1, max(0, fraction)) * Double(Self.count)
        guard to != eaten.to else { return }
        eaten.to = to
        if opened { pulseAt = clock }
    }

    func pulse() { pulseAt = clock }

    /// Dílky postupně vystoupí z drážky. Jednou po startu.
    func open() {
        guard !opened else { return }
        opened = true
        for i in due.indices { due[i] = clock + 0.05 + Double(i) * 0.055 }
        pulseAt = -100
    }

    func frame(at time: Double, still: Bool) -> InfinityFrame {
        if still {
            clock = time
            eaten.x = eaten.to; eaten.v = 0
            return InfinityFrame(eaten: eaten.x, lifts: Array(repeating: opened ? 1 : 0, count: Self.count), tiltX: 0.17, tiltY: -0.12, light: -1.34)
        }
        if clock == 0 { clock = time }
        let missed = time - clock
        if missed > 0.25 {
            for i in due.indices { if let d = due[i] { due[i] = d + missed } }
            pulseAt += missed
        }
        let dt = min(0.05, max(0, missed))
        clock = time
        let steps = max(1, Int((dt / 0.004).rounded(.up)))
        for _ in 0..<steps {
            let h = dt / Double(steps)
            eaten.step(h, 55, 13.5)
            for i in lifts.indices {
                if let d = due[i], clock >= d { due[i] = nil; lifts[i].to = 1; lifts[i].v += 5 }
                lifts[i].step(h, 250, 19)
            }
        }
        follow(dt)
        let tiltX = 0.17 + sin(clock * 0.7) * 0.03 + lean.x
        let tiltY = -0.12 + sin(clock * 0.53 + 1) * 0.04 + lean.y
        var f = InfinityFrame(eaten: min(Double(Self.count), max(0, eaten.x)), tiltX: tiltX, tiltY: tiltY)
        f.light = -1.1 + tiltY * 2.4 + tiltX * 1.2 + sin(clock * 0.23) * 0.2
        f.lifts = lifts.indices.map { i in
            let x = (clock - pulseAt - 0.05 - Double(i) * 0.05) / 0.1
            return max(0, lifts[i].x) + (abs(x) > 4 ? 0 : exp(-x * x) * 0.45 * min(1, max(0, lifts[i].x)))
        }
        return f
    }

    /// Náklon telefonu proti tomu, jak ho člověk drží posledních pár vteřin.
    private func follow(_ dt: Double) {
        guard let g = MotionSource.shared.gravity else { return }
        var from = base ?? g
        let k = 1 - exp(-dt / 2.6)
        from.x += (g.x - from.x) * k
        from.z += (g.z - from.z) * k
        base = from
        func limited(_ v: Double) -> Double { min(0.24, max(-0.24, v * 0.9)) }
        let s = 1 - exp(-dt * 13)
        lean.x += (limited(g.z - from.z) - lean.x) * s
        lean.y += (limited(g.x - from.x) - lean.y) * s
    }
}

enum InfinityRenderer {
    private static let metal = Gradient(stops: [
        (0xb4b2bc, 0), (0xdedde5, 0.09), (0xffffff, 0.17), (0xdcdbe3, 0.26), (0xa09eaa, 0.40),
        (0xcfced8, 0.52), (0xffffff, 0.60), (0xd9d8e0, 0.68), (0xa5a3af, 0.86), (0xb4b2bc, 1)
    ].map { Gradient.Stop(color: Color(hex: UInt32($0.0)), location: $0.1) })
    private static let sideLow = RGB(0x46454c), sideTop = RGB(0x807e88)

    private struct Piece { let slot: ClosedRange<Double>; let top: ClosedRange<Double>?; let lift: Double; let strength: Double }

    static func draw(_ f: InfinityFrame, shape: InfinityShape, in ctx: inout GraphicsContext) {
        let n = f.lifts.count
        guard n > 0 else { return }
        ctx.scaleBy(x: cos(f.tiltY), y: cos(f.tiltX))
        let step = (shape.end - shape.start) / Double(n), gap = 3.2
        let pieces = (0..<n).map { i -> Piece in
            let a = shape.start + Double(i) * step + gap / 2, e = a + step - gap
            let gone = min(1, max(0, f.eaten - Double(i)))
            let lift = f.lifts[i]
            // zbytek dílku i nízký dílek mizí plynule, bez skoku na konci
            let t = min(1, lift / 0.45) * min(1, (1 - gone) / 0.1)
            return Piece(slot: a...e, top: gone < 0.995 ? (a + (e - a) * gone)...e : nil, lift: lift, strength: t * t * (3 - 2 * t))
        }
        layer(pieces, f, shape, shadow: true, &ctx)
        // horní průchod křížením: vyříznout pruh a dotčené dílky nakreslit znovu navrch celé, ať není vidět šev
        let reach = shape.width * 0.95, depth = shape.width * 0.7
        let dir = CGPoint(x: sin(f.tiltY), y: -sin(f.tiltX))
        ctx.stroke(shape.path(shape.length - reach, shape.length + reach).offsetBy(dx: -dir.x * depth / 2, dy: -dir.y * depth / 2),
                   with: .color(.ground), style: StrokeStyle(lineWidth: shape.width + 11))
        let near = pieces.filter { $0.slot.upperBound > shape.length - reach - 4 && $0.slot.lowerBound < shape.length + reach + 4 }
        layer(near, f, shape, shadow: false, &ctx)
    }

    private static func layer(_ pieces: [Piece], _ f: InfinityFrame, _ shape: InfinityShape, shadow: Bool, _ ctx: inout GraphicsContext) {
        let w = shape.width, depth = w * 0.7
        let dir = CGPoint(x: sin(f.tiltY), y: -sin(f.tiltX))
        func at(_ z: Double) -> CGAffineTransform { CGAffineTransform(translationX: dir.x * z, y: dir.y * z) }

        var groove = Path(), floor = Path()
        for p in pieces {
            let path = shape.path(p.slot.lowerBound, p.slot.upperBound)
            groove.addPath(path, transform: at(-depth))
            floor.addPath(path, transform: at(-depth).translatedBy(x: 0, y: 0.8))
        }
        ctx.stroke(groove, with: .color(Color(hex: 0x17171b)), style: StrokeStyle(lineWidth: w))
        ctx.stroke(floor, with: .color(.track), style: StrokeStyle(lineWidth: w - 1.6))

        let up = pieces.filter { $0.top != nil && $0.strength > 0.01 }
        if shadow {
            ctx.drawLayer { g in
                g.addFilter(.blur(radius: 6))
                for p in up {
                    guard let top = p.top else { continue }
                    g.stroke(shape.path(top.lowerBound, top.upperBound).applying(at(-depth * 1.2).translatedBy(x: 0, y: 5)),
                             with: .color(.black.opacity(0.6 * p.strength)), style: StrokeStyle(lineWidth: w * 0.92))
                }
            }
        }
        let solid = up.filter { $0.strength >= 0.999 }
        raise(solid, shape, w, depth, f.light, at, ctx)
        for p in up where p.strength < 0.999 {
            var faded = ctx
            faded.opacity = p.strength
            faded.drawLayer { raise([p], shape, w, depth, f.light, at, $0) }
        }
    }

    private static func raise(_ pieces: [Piece], _ shape: InfinityShape, _ w: Double, _ depth: Double, _ light: Double,
                              _ at: (Double) -> CGAffineTransform, _ g: GraphicsContext) {
        guard !pieces.isEmpty else { return }
        let bodies = pieces.compactMap { p in p.top.map { (shape.path($0.lowerBound, $0.upperBound), p) } }
        let layers = 8
        for k in 0..<layers {
            let part = Double(k) / Double(layers)
            var path = Path()
            for (body, p) in bodies { path.addPath(body, transform: at(-depth + depth * p.lift * part)) }
            g.stroke(path, with: .color(sideLow.mixed(sideTop, part).color), style: StrokeStyle(lineWidth: w))
        }
        var face = Path(), lines = Path(), rim = Path(), inner = Path()
        for (body, p) in bodies {
            guard let top = p.top else { continue }
            let move = at(-depth + depth * p.lift)
            face.addPath(body, transform: move)
            for q in [-0.3, -0.06, 0.18] { lines.addPath(shape.path(top.lowerBound, top.upperBound, q * w), transform: move) }
            rim.addPath(shape.path(top.lowerBound, top.upperBound, w / 2 - 0.5), transform: move)
            inner.addPath(shape.path(top.lowerBound, top.upperBound, -w / 2 + 0.5), transform: move)
        }
        g.stroke(face, with: .conicGradient(metal, center: CGPoint(x: -shape.d, y: 0), angle: .radians(light)), style: StrokeStyle(lineWidth: w))
        g.stroke(lines, with: .color(.black.opacity(0.13)), lineWidth: 0.55)
        g.stroke(rim, with: .color(.white.opacity(0.55)), lineWidth: 0.7)
        g.stroke(inner, with: .color(.white.opacity(0.25)), lineWidth: 0.5)
    }
}

struct InfinityView: View {
    /// snědeno z denního cíle, 0–1
    let eaten: Double
    let opened: Bool
    let paused: Bool

    static let height: CGFloat = 212

    @State private var engine = InfinityEngine()
    @State private var revision = 0
    @State private var onScreen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    /// Kde nekonečno začíná zleva, ať se do něj nepouští text.
    static func leading(_ width: CGFloat) -> CGFloat {
        let k = scale(width)
        return width - (50 + 94 + 74 + 14) * k
    }
    private static func scale(_ width: CGFloat) -> CGFloat { min(1.12, max(0.8, width / 402)) }

    var body: some View {
        let _ = revision
        TimelineView(.animation(paused: reduceMotion || paused || !onScreen || phase == .background)) { time in
            let frame = engine.frame(at: time.date.timeIntervalSinceReferenceDate, still: reduceMotion)
            Canvas { ctx, size in
                let k = Double(Self.scale(size.width))
                let shape = InfinityShape(r: 74 * k, d: 94 * k, width: 23 * k, right: 50 * k)
                ctx.translateBy(x: size.width - 50 * k, y: size.height / 2)
                InfinityRenderer.draw(frame, shape: shape, in: &ctx)
            }
        }
        .frame(height: Self.height)
        .contentShape(Rectangle())
        .onTapGesture {
            engine.pulse()
            Haptics.play("soft")
        }
        .accessibilityHidden(true)
        .onAppear {
            onScreen = true
            engine.set(eaten)
            if opened { engine.open() }
            revision += 1
            MotionSource.shared.start()
        }
        .onDisappear {
            onScreen = false
            MotionSource.shared.stop()
        }
        .onChange(of: eaten) { engine.set(eaten); revision += 1 }
        .onChange(of: opened) { if opened { engine.open(); revision += 1 } }
    }
}
