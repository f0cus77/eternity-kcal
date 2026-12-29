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
    /// 0 = celé uprostřed displeje při startu, 1 = na svém místě
    var travel = 1.0
}

final class InfinityEngine {
    /// dílky vidět na hlavní obrazovce
    static let count = 10
    /// zbytek pravého oka, na svém místě je za okrajem displeje
    static let rest = 4

    private struct Spring {
        var x: Double
        var v = 0.0
        var to: Double
        mutating func step(_ dt: Double, _ k: Double, _ c: Double) { v += (k * (to - x) - c * v) * dt; x += v * dt }
    }

    private var eaten = Spring(x: 0, to: 0)
    private var lifts = (0..<InfinityEngine.count + InfinityEngine.rest).map { _ in Spring(x: 0, to: 0) }
    private var due: [Double?] = Array(repeating: nil, count: InfinityEngine.count + InfinityEngine.rest)
    private var clock = 0.0
    private var pulseAt = -100.0
    private var opened = false
    private var stand = Spring(x: 1.25, to: 0)
    private var fly = Spring(x: 0, to: 0)
    private var wanted = 0.0
    private var base: (x: Double, z: Double)?
    private var lean = (x: 0.0, y: 0.0)

    /// Snědené se ukáže, až když nekonečno letí na svoje místo.
    func set(_ fraction: Double) {
        wanted = min(1, max(0, fraction)) * Double(Self.count)
        guard fly.to == 1, wanted != eaten.to else { return }
        eaten.to = wanted
        pulseAt = clock
    }

    func pulse() { pulseAt = clock }

    /// Start appky: dílky jeden po druhém vystoupí a celé nekonečno se přitom zvedne z polohy naležato.
    func open() {
        guard !opened else { return }
        opened = true
        for i in due.indices { due[i] = clock + 0.04 + Double(i) * 0.042 }
        pulseAt = -100
    }

    /// Odlet na místo. Cestou zapadnou dílky, které už jsou snědené.
    func depart() {
        fly.to = 1
        eaten.to = wanted
    }

    /// všechny dílky už stojí
    var assembled: Bool { opened && due.allSatisfy { $0 == nil } && lifts.allSatisfy { $0.x > 0.94 } }
    var landed: Bool { fly.to == 1 && abs(fly.x - 1) < 0.0015 && abs(fly.v) < 0.02 }

    func settleTravel() { fly = Spring(x: 1, to: 1) }

    /// Rovnou na místě, bez animace.
    func settle() {
        opened = true
        fly = Spring(x: 1, to: 1); stand = Spring(x: 0, to: 0)
        eaten = Spring(x: wanted, to: wanted)
        for i in lifts.indices { lifts[i] = Spring(x: 1, to: 1); due[i] = nil }
    }

    func frame(at time: Double, still: Bool) -> InfinityFrame {
        if still {
            clock = time
            eaten.x = eaten.to; eaten.v = 0
            return InfinityFrame(eaten: eaten.x, lifts: Array(repeating: opened ? 1 : 0, count: lifts.count), tiltX: 0.17, tiltY: -0.12, light: -1.34)
        }
        if clock == 0 {
            clock = time
            for i in due.indices { if let d = due[i] { due[i] = d + time } }
        }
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
            stand.step(h, 46, 11.5)
            fly.step(h, 76, 15.3)
            for i in lifts.indices {
                if let d = due[i], clock >= d { due[i] = nil; lifts[i].to = 1; lifts[i].v += 5 }
                lifts[i].step(h, 250, 19)
            }
        }
        follow(dt)
        let tiltX = 0.17 + sin(clock * 0.7) * 0.03 + lean.x + stand.x
        let tiltY = -0.12 + sin(clock * 0.53 + 1) * 0.04 + lean.y
        var f = InfinityFrame(eaten: min(Double(Self.count), max(0, eaten.x)), tiltX: tiltX, tiltY: tiltY)
        f.travel = fly.x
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
    struct Metal {
        let face: Gradient
        let sideLow: RGB, sideTop: RGB
        let groove: Color, shadow: Color, line: Color
        let rim: Double, inner: Double

        private static func face(_ stops: [(UInt32, Double)]) -> Gradient {
            Gradient(stops: stops.map { Gradient.Stop(color: Color(hex: $0.0), location: $0.1) })
        }

        /// stříbro na černé
        static let silver = Metal(face: face([(0xb4b2bc, 0), (0xdedde5, 0.09), (0xffffff, 0.17), (0xdcdbe3, 0.26), (0xa09eaa, 0.40),
                                              (0xcfced8, 0.52), (0xffffff, 0.60), (0xd9d8e0, 0.68), (0xa5a3af, 0.86), (0xb4b2bc, 1)]),
                                  sideLow: RGB(0x46454c), sideTop: RGB(0x807e88),
                                  groove: Color(hex: 0x17171b), shadow: .black.opacity(0.6), line: .black.opacity(0.13), rim: 0.55, inner: 0.25)
        /// tmavá ocel na bílé
        static let steel = Metal(face: face([(0x36353b, 0), (0x4b4a52, 0.09), (0x86858f, 0.17), (0x4d4c54, 0.26), (0x2b2a30, 0.40),
                                             (0x434249, 0.52), (0x86858f, 0.60), (0x494850, 0.68), (0x2d2c32, 0.86), (0x36353b, 1)]),
                                 sideLow: RGB(0x111114), sideTop: RGB(0x26252a),
                                 groove: Color(hex: 0xcfcfd6), shadow: Color(hex: 0x131316).opacity(0.3), line: .white.opacity(0.1), rim: 0.38, inner: 0.16)
    }

    private struct Piece { let slot: ClosedRange<Double>; let top: ClosedRange<Double>?; let lift: Double; let strength: Double }

    static func draw(_ f: InfinityFrame, shape: InfinityShape, metal: Metal, in ctx: inout GraphicsContext) {
        let n = InfinityEngine.count
        guard f.lifts.count >= n else { return }
        ctx.scaleBy(x: cos(f.tiltY), y: cos(f.tiltX))
        let step = (shape.end - shape.start) / Double(n), gap = 3.2
        var pieces = (0..<n).map { i -> Piece in
            let a = shape.start + Double(i) * step + gap / 2, e = a + step - gap
            let gone = min(1, max(0, f.eaten - Double(i)))
            let lift = f.lifts[i]
            // zbytek dílku i nízký dílek mizí plynule, bez skoku na konci
            let t = min(1, lift / 0.45) * min(1, (1 - gone) / 0.1)
            return Piece(slot: a...e, top: gone < 0.995 ? (a + (e - a) * gone)...e : nil, lift: lift, strength: t * t * (3 - 2 * t))
        }
        if f.travel < 1.02, f.lifts.count > n, abs(f.travel - 1) > 0.0001 {
            // dokud letí, je vidět i zbytek pravého oka
            let m = f.lifts.count - n, long = (2 * shape.length - (shape.end - shape.start)) / Double(m)
            for i in 0..<m {
                let a = shape.end + Double(i) * long + gap / 2, e = a + long - gap
                let lift = f.lifts[n + i], t = min(1, lift / 0.45)
                pieces.append(Piece(slot: a...e, top: a...e, lift: lift, strength: t * t * (3 - 2 * t)))
            }
        }
        layer(pieces, f, shape, metal, shadow: true, &ctx)
        // horní průchod křížením: vyříznout pruh a dotčené dílky nakreslit znovu navrch celé, ať není vidět šev
        let reach = shape.width * 0.95, depth = shape.width * 0.7
        let dir = CGPoint(x: sin(f.tiltY), y: -sin(f.tiltX))
        ctx.stroke(shape.path(shape.length - reach, shape.length + reach).offsetBy(dx: -dir.x * depth / 2, dy: -dir.y * depth / 2),
                   with: .color(.ground), style: StrokeStyle(lineWidth: shape.width + 11))
        let near = pieces.filter { $0.slot.upperBound > shape.length - reach - 4 && $0.slot.lowerBound < shape.length + reach + 4 }
        layer(near, f, shape, metal, shadow: false, &ctx)
    }

    private static func layer(_ pieces: [Piece], _ f: InfinityFrame, _ shape: InfinityShape, _ metal: Metal, shadow: Bool, _ ctx: inout GraphicsContext) {
        let w = shape.width, depth = w * 0.7
        let dir = CGPoint(x: sin(f.tiltY), y: -sin(f.tiltX))
        func at(_ z: Double) -> CGAffineTransform { CGAffineTransform(translationX: dir.x * z, y: dir.y * z) }

        var groove = Path(), floor = Path()
        for p in pieces {
            let path = shape.path(p.slot.lowerBound, p.slot.upperBound)
            groove.addPath(path, transform: at(-depth))
            floor.addPath(path, transform: at(-depth).translatedBy(x: 0, y: 0.8))
        }
        ctx.stroke(groove, with: .color(metal.groove), style: StrokeStyle(lineWidth: w))
        ctx.stroke(floor, with: .color(.track), style: StrokeStyle(lineWidth: w - 1.6))

        let up = pieces.filter { $0.top != nil && $0.strength > 0.01 }
        if shadow {
            ctx.drawLayer { g in
                g.addFilter(.blur(radius: 6))
                for p in up {
                    guard let top = p.top else { continue }
                    g.stroke(shape.path(top.lowerBound, top.upperBound).applying(at(-depth * 1.2).translatedBy(x: 0, y: 5)),
                             with: .color(metal.shadow.opacity(p.strength)), style: StrokeStyle(lineWidth: w * 0.92))
                }
            }
        }
        let solid = up.filter { $0.strength >= 0.999 }
        raise(solid, shape, metal, w, depth, f, at, ctx)
        for p in up where p.strength < 0.999 {
            var faded = ctx
            faded.opacity = p.strength
            faded.drawLayer { raise([p], shape, metal, w, depth, f, at, $0) }
        }
    }

    private static func raise(_ pieces: [Piece], _ shape: InfinityShape, _ metal: Metal, _ w: Double, _ depth: Double, _ f: InfinityFrame,
                              _ at: (Double) -> CGAffineTransform, _ g: GraphicsContext) {
        guard !pieces.isEmpty else { return }
        let bodies = pieces.compactMap { p in p.top.map { (shape.path($0.lowerBound, $0.upperBound), p) } }
        let layers = 8
        for k in 0..<layers {
            let part = Double(k) / Double(layers)
            var path = Path()
            for (body, p) in bodies { path.addPath(body, transform: at(-depth + depth * p.lift * part)) }
            g.stroke(path, with: .color(metal.sideLow.mixed(metal.sideTop, part).color), style: StrokeStyle(lineWidth: w))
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
        g.stroke(face, with: .conicGradient(metal.face, center: CGPoint(x: -shape.d * min(1, max(0, f.travel)), y: 0), angle: .radians(f.light)), style: StrokeStyle(lineWidth: w))
        g.stroke(lines, with: .color(metal.line), lineWidth: 0.55)
        g.stroke(rim, with: .color(.white.opacity(metal.rim)), lineWidth: 0.7)
        g.stroke(inner, with: .color(.white.opacity(metal.inner)), lineWidth: 0.5)
    }
}

struct InfinityView: View {
    let engine: InfinityEngine
    /// snědeno z denního cíle, 0–1
    let eaten: Double
    /// false, dokud ho při startu kreslí IntroView
    let shown: Bool
    let paused: Bool

    static let height: CGFloat = 212

    @State private var revision = 0
    @State private var onScreen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase

    /// Kde nekonečno začíná zleva, ať se do něj nepouští text.
    static func leading(_ width: CGFloat) -> CGFloat {
        let k = scale(width)
        return width - (50 + 94 + 74 + 14) * k
    }
    static func scale(_ width: CGFloat) -> CGFloat { min(1.12, max(0.8, width / 402)) }
    static func shape(_ width: CGFloat) -> InfinityShape {
        let k = Double(scale(width))
        return InfinityShape(r: 74 * k, d: 94 * k, width: 23 * k, right: 50 * k)
    }

    var body: some View {
        let _ = revision
        TimelineView(.animation(paused: reduceMotion || paused || !shown || !onScreen || phase == .background)) { time in
            let frame = shown ? engine.frame(at: time.date.timeIntervalSinceReferenceDate, still: reduceMotion) : nil
            Canvas { ctx, size in
                guard let frame else { return }
                ctx.translateBy(x: size.width - 50 * Self.scale(size.width), y: size.height / 2)
                InfinityRenderer.draw(frame, shape: Self.shape(size.width), metal: scheme == .light ? .steel : .silver, in: &ctx)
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
            revision += 1
            MotionSource.shared.start()
        }
        .onDisappear {
            onScreen = false
            MotionSource.shared.stop()
        }
        .onChange(of: eaten) { engine.set(eaten); revision += 1 }
    }
}

/// Start appky: celé nekonečno uprostřed na čistém podkladu, pak odletí na svoje místo a pravé oko zajede za okraj.
struct IntroView: View {
    let engine: InfinityEngine
    /// řádek na hlavní obrazovce, kde nekonečno bydlí (globálně)
    let home: () -> CGRect
    let leaving: () -> Void
    let done: () -> Void

    @State private var clear = false
    /// systémová startovní obrazovka je vždycky tmavá, ve světlém režimu se z ní rozsvítí
    @State private var lit = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private static let small = 0.78

    var body: some View {
        ZStack {
            Color.ground.opacity(clear ? 0 : 1)
            TimelineView(.animation(paused: reduceMotion)) { time in
                let frame = engine.frame(at: time.date.timeIntervalSinceReferenceDate, still: reduceMotion)
                Canvas { ctx, size in
                    let row = home(), k = InfinityView.scale(size.width), p = frame.travel
                    let from = CGPoint(x: size.width / 2, y: size.height * 0.47)
                    let to = CGPoint(x: size.width - 50 * k, y: row.height > 0 ? row.midY : 232)
                    ctx.translateBy(x: from.x + (to.x - from.x) * p, y: from.y + (to.y - from.y) * p)
                    let zoom = Self.small + (1 - Self.small) * p
                    ctx.scaleBy(x: zoom, y: zoom)
                    InfinityRenderer.draw(frame, shape: InfinityView.shape(size.width), metal: scheme == .light ? .steel : .silver, in: &ctx)
                }
            }
            if scheme == .light { Color(hex: 0x08080a).opacity(lit ? 0 : 1) }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .accessibilityHidden(true)
        .onAppear { withAnimation(.easeOut(duration: 0.32)) { lit = true } }
        .task { await run() }
    }

    private func run() async {
        guard !reduceMotion else {
            engine.settle()
            leaving()
            done()
            return
        }
        engine.open()
        // čeká na skutečně složené nekonečno: při pomalém startu by jinak odletělo napůl
        for _ in 0..<220 {
            try? await Task.sleep(for: .milliseconds(16))
            if engine.assembled { break }
        }
        try? await Task.sleep(for: .milliseconds(200))
        engine.depart()
        withAnimation(.easeOut(duration: 0.4)) { clear = true }
        leaving()
        // pojistka: úvod skončí i kdyby se snímky nekreslily
        for _ in 0..<180 {
            try? await Task.sleep(for: .milliseconds(16))
            if engine.landed { break }
        }
        engine.settleTravel()
        done()
    }
}
