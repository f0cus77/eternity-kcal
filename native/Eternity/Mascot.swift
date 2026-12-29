import SwiftUI
import UIKit

// MARK: - Nativní maskot
// Krystalový blob z webu (src/components/Mascot.tsx + lib/blob.ts) přepsaný do SwiftUI:
// stejný živý obrys (14 bodů, Catmull-Rom), stejné oči a nálady, stejná fyzika docku.
// Navíc: tělo je skutečné Liquid Glass (láme pozadí) s plynoucím mesh gradientem a okno
// Zapsat jídlo z něj vyrůstá systémovým morphem (zoom přechod sheetu ze zdroje).

enum MascotMood: String { case calm, progress, success, workout, loading, error }

enum SquashKind { case poke, hop, feed, settle, nudge }

/// Jeden snímek maskota – SwiftUI z něj jen kreslí.
struct MascotFrame {
    var t: Double = 0
    var amp: Double = 0.14
    var seed: Double = Double.random(in: 0..<100)
    var clock: Double = 0
    var eyeX: Double = 0
    var eyeY: Double = 0
    var mood: MascotMood = .calm
    /// celá deformace těla kolem středu (squash, natažení, náklon, velikost) v bodech těla.
    /// Jde přímo do tvaru skla, takže sklo jede s tělem (systémové sklo nesleduje transformace vrstvy).
    var shape: CGAffineTransform = .identity
    var haloScale: Double = 1
}

final class MascotModel: ObservableObject {
    @Published var frame = MascotFrame()
}

/// Živý obrys: uzavřená křivka přes 14 bodů, poloměr skládá otáčející se tvarové módy.
struct BlobShape: Shape {
    var t: Double
    var amp: Double
    var seed: Double
    var transform: CGAffineTransform = .identity

    func path(in rect: CGRect) -> Path {
        let n = 14
        let s = seed
        let flow = 0.5 + 0.5 * sin(t * 0.31 + s)
        let k2 = 0.3 + 0.32 * flow
        let k3 = 0.36 - 0.2 * flow
        let breathe = 1 + 0.035 * sin(t * 1.05 + s * 0.7) * min(1.6, amp / 0.14)
        let scale = min(rect.width, rect.height) / 100
        let cx = rect.midX, cy = rect.midY
        var pts: [CGPoint] = []
        for i in 0..<n {
            let th = Double(i) / Double(n) * .pi * 2 - .pi / 2
            var wave = sin(2 * th + t * 0.52 + s) * k2
            wave += sin(3 * th - t * 0.74 + s * 1.7) * k3
            wave += sin(4 * th + t * 0.97 + s * 2.3) * 0.14
            wave += sin(5 * th - t * 1.21 + s * 3.1) * 0.06
            wave += sin(t * 1.43 + s * 2.3 + Double(i) * 2.9) * 0.08
            let r = 46 * breathe * (1 + amp * wave)
            let local = CGPoint(x: cos(th) * r * scale, y: sin(th) * r * scale).applying(transform)
            pts.append(CGPoint(x: cx + local.x, y: cy + local.y))
        }
        var path = Path()
        path.move(to: pts[0])
        for i in 0..<n {
            let p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n]
            path.addCurve(
                to: p2,
                control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
        }
        path.closeSubpath()
        return path
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: opacity)
    }
}

enum MascotPalette {
    static let a = Color(hex: 0x335fcf), b = Color(hex: 0x9342c1), c = Color(hex: 0xda3dc0), d = Color(hex: 0xff658d), e = Color(hex: 0xff9344)
    static let core = Color(hex: 0xffe1ec), rim = Color(hex: 0xff9ac8), rim2 = Color(hex: 0x9fb4ff), iri = Color(hex: 0xfbb246)
}

/// Záře kolem maskota (pod tělem). V načítání sytější a rychlejší.
struct MascotHalo: View {
    let frame: MascotFrame
    let size: CGFloat

    var body: some View {
        let loading = frame.mood == .loading
        let period = loading ? 1.8 : 4.8
        let pulse = 0.5 - 0.5 * cos(frame.clock / period * 2 * .pi)
        let rgb: (Double, Double, Double) = loading ? (218, 61, 192) : (249, 80, 161)
        let color = Color(.sRGB, red: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255)
        let side = size * 1.84
        return Circle()
            .fill(RadialGradient(stops: [
                .init(color: color.opacity(0.62), location: 0),
                .init(color: color.opacity(0.5), location: 0.2),
                .init(color: color.opacity(0.32), location: 0.36),
                .init(color: color.opacity(0.17), location: 0.52),
                .init(color: color.opacity(0.07), location: 0.67),
                .init(color: color.opacity(0.02), location: 0.83),
                .init(color: color.opacity(0), location: 1),
            ], center: .center, startRadius: 0, endRadius: side * 0.5 * 0.93))
            .frame(width: side, height: side)
            .scaleEffect((1 + 0.05 * pulse) * frame.haloScale)
            .opacity(1 - 0.22 * pulse)
            .allowsHitTesting(false)
    }
}

/// Tělo maskota: sklo, plynoucí barvy, jádro, okraj, odlesky a oči.
struct MascotBodyArt: View {
    let frame: MascotFrame
    /// šířka maskota (výška = šířka · 196/210 jako na webu)
    let size: CGFloat
    var glass = true

    var body: some View {
        let h = size * 196 / 210
        let u = h / 100
        let c = frame.clock
        let a = frame.shape
        // deformace kolem středu těla (transformEffect počítá od levého horního rohu)
        let centered = CGAffineTransform(translationX: -size / 2, y: -h / 2)
            .concatenating(a)
            .concatenating(CGAffineTransform(translationX: size / 2, y: h / 2))
        return ZStack {
            // skutečné Liquid Glass ve tvaru už zdeformovaného těla: láme, co je pod maskotem
            if glass {
                Color.clear
                    .frame(width: size, height: h)
                    .modifier(BlobGlass(shape: BlobShape(t: frame.t, amp: frame.amp, seed: frame.seed, transform: a), on: true))
            }
            ZStack {
                ZStack {
                    colors(c)
                        .opacity(glass ? 0.62 : 1)
                    // duhový odlesk vlevo dole (v chybě zhasne)
                    RadialGradient(colors: [MascotPalette.iri.opacity(0.5), MascotPalette.iri.opacity(0)],
                                   center: UnitPoint(x: 0.06, y: 0.64), startRadius: 0, endRadius: h * 0.5)
                        .opacity(frame.mood == .error ? 0 : 1)
                    // teplé jádro
                    RadialGradient(stops: [.init(color: MascotPalette.core.opacity(0.38), location: 0),
                                           .init(color: MascotPalette.core.opacity(0.18), location: 0.6),
                                           .init(color: MascotPalette.core.opacity(0), location: 1)],
                                   center: UnitPoint(x: 0.44, y: 0.56), startRadius: 0, endRadius: h * 0.52)
                    // rozmazaný barevný okraj uvnitř obrysu
                    BlobShape(t: frame.t, amp: frame.amp, seed: frame.seed)
                        .stroke(LinearGradient(stops: [.init(color: Color(hex: 0xfff4ec), location: 0),
                                                       .init(color: MascotPalette.rim, location: 0.55),
                                                       .init(color: MascotPalette.rim2, location: 1)],
                                                startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 6 * u)
                        .blur(radius: 1.8 * u)
                    // horní lesk
                    RadialGradient(stops: [.init(color: .white.opacity(0.7), location: 0),
                                           .init(color: .white.opacity(0.18), location: 0.55),
                                           .init(color: .white.opacity(0), location: 1)],
                                   center: UnitPoint(x: 0.46, y: 0.12), startRadius: 0, endRadius: h * 0.42)
                    // ostré světýlko
                    Ellipse().fill(Color.white.opacity(0.72))
                        .frame(width: 11 * u, height: 5.2 * u)
                        .rotationEffect(.degrees(-30))
                        .offset(x: -19 * u, y: -25 * u)
                }
                .frame(width: h, height: h)
                .clipShape(BlobShape(t: frame.t, amp: frame.amp, seed: frame.seed))

                MascotEyes(frame: frame, width: size * 0.62)
                    .offset(x: frame.eyeX * 0.09 * size * 0.62, y: frame.eyeY * 0.07 * size * 0.62)
            }
            .frame(width: size, height: h)
            .transformEffect(centered)
        }
        .frame(width: size, height: h)
        .allowsHitTesting(false)
    }

    /// Plynoucí barvy: mesh gradient, jehož vnitřní body se pomalu toulají (iOS 18+).
    @ViewBuilder private func colors(_ c: Double) -> some View {
        let p = MascotPalette.self
        if #available(iOS 18.0, *) {
            let w = { (k: Double, ph: Double) in Float(0.08 * sin(c * k + ph)) }
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5 + w(0.41, 0), 0], [1, 0],
                [0, 0.5 + w(0.37, 1)], [0.5 + w(0.53, 2), 0.5 + w(0.47, 3)], [1, 0.5 + w(0.43, 4)],
                [0, 1], [0.5 + w(0.39, 5), 1], [1, 1],
            ], colors: [
                p.c, p.b, p.a,
                p.d, p.c, p.b,
                p.e, p.d, p.c,
            ], smoothsColors: true)
        } else {
            LinearGradient(stops: [.init(color: p.a, location: 0), .init(color: p.b, location: 0.28), .init(color: p.c, location: 0.52),
                                   .init(color: p.d, location: 0.76), .init(color: p.e, location: 1)],
                           startPoint: UnitPoint(x: 0.9, y: 0.05), endPoint: UnitPoint(x: 0.1, y: 0.95))
        }
    }
}

/// Skutečné Liquid Glass pod tělem (iOS 26): kraje lámou pozadí, barvy jsou nad ním lehce průsvitné.
struct BlobGlass: ViewModifier {
    let shape: BlobShape
    let on: Bool

    func body(content: Content) -> some View {
        if on, #available(iOS 26.0, *) {
            content.glassEffect(.clear, in: shape)
        } else {
            content
        }
    }
}

/// Oči: svítící bílé pilulky, ^^ při radosti, tečky při načítání, zmatené mrkání při chybě.
struct MascotEyes: View {
    let frame: MascotFrame
    let width: CGFloat

    var body: some View {
        let u = width / 100
        let c = frame.clock
        return ZStack {
            switch frame.mood {
            case .success:
                Path { path in
                    path.move(to: CGPoint(x: 25 * u, y: 54 * u)); path.addQuadCurve(to: CGPoint(x: 44 * u, y: 54 * u), control: CGPoint(x: 34.5 * u, y: 37 * u))
                    path.move(to: CGPoint(x: 56 * u, y: 54 * u)); path.addQuadCurve(to: CGPoint(x: 75 * u, y: 54 * u), control: CGPoint(x: 65.5 * u, y: 37 * u))
                }
                .stroke(Color.white, style: StrokeStyle(lineWidth: 7 * u, lineCap: .round, lineJoin: .round))
            case .loading:
                ForEach(0..<3, id: \.self) { i in
                    let phase = (c - Double(i) * 0.12) / 0.9
                    let lift = (0.5 - 0.5 * cos(phase * 2 * .pi)) * 0.34 * 14 * u
                    Circle().fill(Color.white)
                        .frame(width: 14 * u, height: 14 * u)
                        .position(x: (33 + Double(i) * 17) * u, y: 48 * u - lift)
                }
            case .error:
                let (sy, rot) = Self.confused(c)
                ZStack {
                    pill(x: 25, y: 34, w: 19, h: 27, u: u)
                    pill(x: 57, y: 27, w: 19, h: 36, u: u)
                }
                .scaleEffect(x: 1, y: sy, anchor: UnitPoint(x: 0.505, y: 0.45))
                .rotationEffect(.degrees(rot), anchor: UnitPoint(x: 0.505, y: 0.45))
            default:
                let blink = Self.blink(c)
                ZStack {
                    pill(x: 24, y: 30, w: 21, h: 34, u: u)
                    pill(x: 55, y: 30, w: 21, h: 34, u: u)
                }
                .scaleEffect(x: 1, y: blink, anchor: UnitPoint(x: 0.5, y: 0.47))
            }
        }
        .frame(width: width, height: width)
        .shadow(color: .white.opacity(0.85), radius: 4.2 * u)
        .shadow(color: .white.opacity(0.5), radius: 4.2 * u)
    }

    private func pill(x: Double, y: Double, w: Double, h: Double, u: CGFloat) -> some View {
        Capsule().fill(Color.white)
            .frame(width: w * u, height: h * u)
            .position(x: (x + w / 2) * u, y: (y + h / 2) * u)
    }

    /// mrknutí každých 5,2 s (92 % → 95 % zavřít, → 100 % otevřít)
    static func blink(_ clock: Double) -> Double {
        let p = clock.truncatingRemainder(dividingBy: 5.2) / 5.2
        if p < 0.92 { return 1 }
        if p < 0.95 { return 1 - 0.9 * (p - 0.92) / 0.03 }
        return 0.1 + 0.9 * (p - 0.95) / 0.05
    }

    static func confused(_ clock: Double) -> (Double, Double) {
        let p = clock.truncatingRemainder(dividingBy: 2.6) / 2.6
        let keys: [(Double, Double, Double)] = [(0, 1, 0), (0.3, 1, 0), (0.36, 0.12, -4), (0.4, 1, -4), (0.42, 0.12, -4), (0.44, 1, 0), (1, 1, 0)]
        for i in 1..<keys.count where p <= keys[i].0 {
            let a = keys[i - 1], b = keys[i]
            let k = (p - a.0) / max(0.0001, b.0 - a.0)
            let e = k * k * (3 - 2 * k)
            return (a.1 + (b.1 - a.1) * e, a.2 + (b.2 - a.2) * e)
        }
        return (1, 0)
    }
}

/// Kořen v docku: záře + tělo, 200×200 bodů kolem středu.
struct MascotDockView: View {
    @ObservedObject var model: MascotModel

    var body: some View {
        ZStack {
            MascotHalo(frame: model.frame, size: 78)
            MascotBodyArt(frame: model.frame, size: 78)
        }
        .frame(width: MascotDock.box, height: MascotDock.box)
    }
}

/// Kopie maskota ve vrstvě panelu: zdroj morphu okna (zoom přechod) – vypadá stejně a sedí na stejném místě.
struct MascotMorphSource: View {
    @ObservedObject var model: MascotModel
    let center: CGPoint
    let namespace: Namespace.ID

    var body: some View {
        ZStack {
            MascotHalo(frame: model.frame, size: 78).position(center)
            source.position(center)
        }
        .ignoresSafeArea()
    }

    @ViewBuilder private var source: some View {
        let art = MascotBodyArt(frame: model.frame, size: 78)
        if #available(iOS 18.0, *) {
            art.matchedTransitionSource(id: "mascot", in: namespace) { $0.clipShape(RoundedRectangle(cornerRadius: 37, style: .continuous)).background(.clear) }
        } else {
            art
        }
    }
}

/// Plocha docku: dotyky jen v kruhu maskota, jinde propadají do webu.
final class MascotContainer: UIView {
    weak var dock: MascotDock?

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard alpha > 0.05, !isHidden else { return false }
        return hypot(point.x - bounds.midX, point.y - bounds.midY) < 46
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = touches.first { dock?.touchBegan(t) } }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = touches.first { dock?.touchMoved(t) } }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = touches.first { dock?.touchEnded(t, cancelled: false) } }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = touches.first { dock?.touchEnded(t, cancelled: true) } }

    override func accessibilityActivate() -> Bool { dock?.open(); return true }
}

/// Dock s maskotem nad webem. Fyzika „ve vodě“ převzatá z webu: táhne se za prstem se zpožděním,
/// natahuje se ve směru pohybu, po puštění pluje, odrazí se od okrajů a vlnovkou připlave zpátky.
final class MascotDock: NSObject {
    static let box: CGFloat = 420
    private static let half: CGFloat = 40
    private static let introScale: CGFloat = 190 / 78
    private static let introHold = 0.65

    enum Phase { case intro, fly, home, drag, free, ret }

    let model = MascotModel()
    let container = MascotContainer(frame: CGRect(x: 0, y: 0, width: MascotDock.box, height: MascotDock.box))
    private let host: UIHostingController<MascotDockView>
    private weak var parent: UIView?
    private var link: CADisplayLink?
    private var lastScrollY: CGFloat = 0
    private var scrollLookUntil: CFTimeInterval = 0
    private var scrollLookDir: Double = 0

    var onTap: (() -> Void)?
    var onIntroDone: (() -> Void)?

    // stav z webu
    private var mood: MascotMood = .calm
    private var hidden = false
    /// místo na obrazovce, na které maskot kouká
    var eyeRect: CGRect?
    private var feed = 0
    private var pendingFeed = false
    private var introSeen = false
    private(set) var morphing = false

    // fyzika
    private var phase: Phase = .home
    private var x: CGFloat = 0, y: CGFloat = 0, vx: CGFloat = 0, vy: CGFloat = 0
    private var scale: CGFloat = 1, vs: CGFloat = 0
    private var appear: CGFloat = 1, appearV: CGFloat = 0, appearTarget: CGFloat = 1
    private var tilt = 0.0
    private var booting = false
    private var cover: UIView?
    private var introT = 0.0, homeT = 0.0, clock = 0.0
    private var tx: CGFloat = 0, ty: CGFloat = 0
    private var grab = CGPoint.zero, start = CGPoint.zero
    private var moved = false, held = false, tracking = false
    private var slowFor = 0.0, freeFor = 0.0
    private var strain = (xx: 0.0, yy: 0.0, xy: 0.0)
    private var strainV = (xx: 0.0, yy: 0.0, xy: 0.0)
    private var excite = 0.0
    private var forcedLook: (Double, Double)?
    private var squashKind: SquashKind?
    private var squashStart: CFTimeInterval = 0
    private var lastTime: CFTimeInterval = 0
    private var paused = false
    private var tapPendingMorph: CFTimeInterval = 0
    private let reduce = UIAccessibility.isReduceMotionEnabled

    init(in parent: UIView) {
        host = UIHostingController(rootView: MascotDockView(model: model))
        super.init()
        self.parent = parent
        host.view.backgroundColor = .clear
        host.view.frame = container.bounds
        host.view.isUserInteractionEnabled = false
        host.overrideUserInterfaceStyle = .dark
        if #available(iOS 16.4, *) { host.safeAreaRegions = [] }
        container.addSubview(host.view)
        container.backgroundColor = .clear
        container.dock = self
        container.isAccessibilityElement = true
        container.accessibilityLabel = "Zapsat jídlo"
        container.accessibilityTraits = .button
        parent.addSubview(container)
        place()

        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    // MARK: Stav z webu

    func update(mood newMood: MascotMood, hidden newHidden: Bool, intro: Bool, feed newFeed: Int) {
        let previous = mood
        mood = newMood
        if newFeed > feed { pendingFeed = true }
        feed = newFeed
        if newMood == .success && previous != .success {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.squash(.hop) }
        }
        if booting {
            releaseBoot()
        } else if intro && !introSeen {
            startIntro()
        } else if intro && phase != .intro && phase != .fly {
            // web po znovunačtení čeká na konec úvodu, který už proběhl
            onIntroDone?()
        }
        introSeen = introSeen || intro
        setHidden(newHidden)
        if !hidden && !morphing { flushFeed() }
    }

    /// Hned po spuštění appky: maskot uprostřed na tmavém krytu, než se načte web.
    func startBoot() {
        guard let parent else { return }
        let cover = UIView(frame: parent.bounds)
        cover.backgroundColor = UIColor(red: 0x08 / 255.0, green: 0x08 / 255.0, blue: 0x0a / 255.0, alpha: 1)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        parent.insertSubview(cover, belowSubview: container)
        self.cover = cover
        booting = true
        introSeen = true
        phase = .intro
        x = 0; y = parent.bounds.midY - homePoint().y; vx = 0; vy = 0
        scale = Self.introScale; vs = 0; introT = 0
        place()
        // pojistka: kryt zmizí i kdyby se převod dat zasekl
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.releaseBoot() }
    }

    /// Web je připravený: kryt se rozplyne a maskot hned dopluje do docku.
    func releaseBoot() {
        guard booting else { return }
        booting = false
        if let parent, let cover {
            parent.bringSubviewToFront(cover)
            parent.bringSubviewToFront(container)
        }
        introT = max(introT, Self.introHold - 0.1)
        if reduce {
            phase = .home; x = 0; y = 0; scale = 1
            place()
            onIntroDone?()
        }
        UIView.animate(withDuration: 0.38, delay: 0.04, options: [.curveEaseOut]) {
            self.cover?.alpha = 0
        } completion: { _ in
            self.cover?.removeFromSuperview()
            self.cover = nil
        }
    }

    private func startIntro() {
        guard let parent, !reduce else { onIntroDone?(); return }
        let home = homePoint()
        phase = .intro
        x = 0; y = parent.bounds.midY - home.y; vx = 0; vy = 0
        scale = Self.introScale; vs = 0; introT = 0
        place()
    }

    private func setHidden(_ value: Bool) {
        guard value != hidden else { return }
        hidden = value
        if value {
            phase = .home; x = 0; y = 0; vx = 0; vy = 0; homeT = 0; held = false
            appearTarget = 0.55
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
                self.container.alpha = 0
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
                if self?.hidden == true { self?.paused = true }
            }
        } else {
            paused = false
            guard !morphing else { return }
            appear = 0.55; appearV = 0; appearTarget = 1
            UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                self.container.alpha = 1
            }
            flushFeed()
        }
    }

    private func flushFeed() {
        guard pendingFeed else { return }
        pendingFeed = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in self?.squash(.feed) }
    }

    // MARK: Morph do okna

    /// Klepnutí na maskota → web otevře Zapsat jídlo; to okno pak vyroste z maskota (platí 1,5 s).
    func consumeMorphTap() -> Bool {
        let fresh = CACurrentMediaTime() < tapPendingMorph
        tapPendingMorph = 0
        return fresh && !hidden && container.alpha > 0.5
    }

    /// střed maskota v souřadnicích okna (pro kopii ve vrstvě panelu)
    func windowCenter() -> CGPoint {
        container.superview?.convert(container.center, to: nil) ?? container.center
    }

    func beginMorph() {
        morphing = true
        phase = .home; x = 0; y = 0; vx = 0; vy = 0
        container.alpha = 0
    }

    func endMorph() {
        morphing = false
        guard !hidden else { return }
        paused = false
        container.alpha = 1
        appear = 1; appearV = 0; appearTarget = 1
        if pendingFeed { flushFeed() } else { squash(.settle) }
    }

    // MARK: Dotyky

    private func homePoint() -> CGPoint {
        guard let parent else { return .zero }
        return CGPoint(x: parent.bounds.midX, y: parent.bounds.height - parent.safeAreaInsets.bottom - 40)
    }

    private func bounds() -> (minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat) {
        guard let parent else { return (0, 0, 0, 0) }
        let home = homePoint()
        let top = parent.safeAreaInsets.top + 6
        return (Self.half + 6 - home.x, parent.bounds.width - Self.half - 6 - home.x,
                top + Self.half - home.y, parent.bounds.height - Self.half - 6 - home.y)
    }

    func touchBegan(_ touch: UITouch) {
        guard !hidden, !morphing, phase != .intro, phase != .fly, let parent else { return }
        let p = touch.location(in: parent)
        let home = homePoint()
        tracking = true
        start = p
        grab = CGPoint(x: p.x - (home.x + x), y: p.y - (home.y + y))
        moved = false
    }

    func touchMoved(_ touch: UITouch) {
        guard tracking, !reduce, let parent else { return }
        let p = touch.location(in: parent)
        if !moved && hypot(p.x - start.x, p.y - start.y) < 8 { return }
        if !moved { moved = true; phase = .drag; held = true; Haptics.play("light") }
        let b = bounds()
        let home = homePoint()
        tx = max(b.minX - 30, min(b.maxX + 30, p.x - grab.x - home.x))
        ty = max(b.minY - 30, min(b.maxY + 30, p.y - grab.y - home.y))
    }

    func touchEnded(_ touch: UITouch, cancelled: Bool) {
        guard tracking else { return }
        tracking = false
        if moved {
            phase = .free
            vx *= 1.15; vy *= 1.15
            freeFor = 0; slowFor = 0
            held = false
            squash(.poke)
        } else if !cancelled {
            open()
        }
    }

    func open() {
        guard !hidden, !morphing, phase != .intro, phase != .fly else { return }
        phase = .home; x = 0; y = 0; vx = 0; vy = 0
        squash(.poke)
        tapPendingMorph = CACurrentMediaTime() + 1.5
        onTap?()
    }

    func scrolled(_ offset: CGFloat) {
        let delta = offset - lastScrollY
        lastScrollY = offset
        guard !reduce, abs(delta) > 0.01 else { return }
        if phase == .home {
            vy = max(-460, min(460, vy - max(-320, min(320, delta * 20))))
            vx = max(-200, min(200, vx + CGFloat(sin(clock * 3.1)) * min(70, abs(delta) * 2.5)))
        }
        scrollLookDir = delta > 0 ? 1 : -1
        scrollLookUntil = CACurrentMediaTime() + 0.18
    }

    // MARK: Želé

    func squash(_ kind: SquashKind) {
        guard !reduce else { return }
        squashKind = kind
        squashStart = CACurrentMediaTime()
    }

    private struct Key { let o: Double; let sx: Double; let sy: Double; let ty: Double; let rot: Double }

    private static func keys(_ kind: SquashKind) -> (Double, [Key]) {
        switch kind {
        case .poke: return (0.62, [Key(o: 0, sx: 1, sy: 1, ty: 0, rot: 0), Key(o: 0.25, sx: 1.16, sy: 0.84, ty: 0, rot: 0), Key(o: 0.55, sx: 0.91, sy: 1.1, ty: 0, rot: 0), Key(o: 0.8, sx: 1.03, sy: 0.97, ty: 0, rot: 0), Key(o: 1, sx: 1, sy: 1, ty: 0, rot: 0)])
        case .hop: return (0.76, [Key(o: 0, sx: 1, sy: 1, ty: 0, rot: 0), Key(o: 0.16, sx: 1.14, sy: 0.86, ty: 0.04, rot: 0), Key(o: 0.45, sx: 0.9, sy: 1.12, ty: -0.34, rot: 0), Key(o: 0.72, sx: 1.12, sy: 0.88, ty: 0.03, rot: 0), Key(o: 1, sx: 1, sy: 1, ty: 0, rot: 0)])
        case .feed: return (0.72, [Key(o: 0, sx: 1, sy: 1, ty: 0, rot: 0), Key(o: 0.35, sx: 1.24, sy: 1.2, ty: 0, rot: 0), Key(o: 0.65, sx: 0.94, sy: 0.96, ty: 0, rot: 0), Key(o: 0.85, sx: 1.03, sy: 1.02, ty: 0, rot: 0), Key(o: 1, sx: 1, sy: 1, ty: 0, rot: 0)])
        case .settle: return (0.28, [Key(o: 0, sx: 1.035, sy: 0.955, ty: 0, rot: 0), Key(o: 0.55, sx: 0.99, sy: 1.015, ty: 0, rot: 0), Key(o: 1, sx: 1, sy: 1, ty: 0, rot: 0)])
        case .nudge: return (0.62, [Key(o: 0, sx: 1, sy: 1, ty: 0, rot: 0), Key(o: 0.3, sx: 1.05, sy: 0.96, ty: 0, rot: -7), Key(o: 0.6, sx: 0.98, sy: 1.03, ty: 0, rot: 5), Key(o: 1, sx: 1, sy: 1, ty: 0, rot: 0)])
        }
    }

    /// cubic-bezier jako v CSS (x1, y1, x2, y2), t → průběh (může přestřelit)
    private static func bezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ t: Double) -> Double {
        func coord(_ s: Double, _ a: Double, _ b: Double) -> Double { 3 * a * s * (1 - s) * (1 - s) + 3 * b * s * s * (1 - s) + s * s * s }
        var s = t
        for _ in 0..<8 {
            let x = coord(s, x1, x2) - t
            let dx = 3 * x1 * (1 - s) * (1 - s) + 6 * (x2 - x1) * s * (1 - s) + 3 * (1 - x2) * s * s
            if abs(dx) < 1e-6 { break }
            s = min(1, max(0, s - x / dx))
        }
        return coord(s, y1, y2)
    }

    private func squashFrame(_ now: CFTimeInterval) -> Key {
        let rest = Key(o: 0, sx: 1, sy: 1, ty: 0, rot: 0)
        guard let kind = squashKind else { return rest }
        let (duration, keys) = Self.keys(kind)
        let raw = (now - squashStart) / duration
        if raw >= 1 { squashKind = nil; return rest }
        let p = kind == .settle ? Self.bezier(0.2, 0.8, 0.3, 1, raw) : Self.bezier(0.3, 1.2, 0.5, 1, raw)
        let q = max(0, min(1, p))
        for i in 1..<keys.count where q <= keys[i].o {
            let a = keys[i - 1], b = keys[i]
            let k = (q - a.o) / max(0.0001, b.o - a.o)
            return Key(o: q, sx: a.sx + (b.sx - a.sx) * k, sy: a.sy + (b.sy - a.sy) * k, ty: a.ty + (b.ty - a.ty) * k, rot: a.rot + (b.rot - a.rot) * k)
        }
        return rest
    }

    // MARK: Smyčka

    @objc private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = lastTime == 0 ? 1.0 / 120 : min(0.033, now - lastTime)
        lastTime = now
        if paused && !morphing { return }
        clock += dt
        if !reduce { physics(dt) }
        homeT = phase == .home ? homeT + dt : 0
        // znovu ukázaný maskot pruží z 0,55 do plné velikosti
        appearV += (-(appear - appearTarget) * 300 - appearV * 22) * CGFloat(dt)
        appear += appearV * CGFloat(dt)
        place()
        render(dt, now: now)
    }

    private func physics(_ dtD: Double) {
        let dt = CGFloat(dtD)
        switch phase {
        case .intro:
            // drží se uprostřed obrazovky (i když se mezitím ustálí safe area)
            if let parent { y = parent.bounds.midY - homePoint().y }
            introT += dtD
            if introT >= Self.introHold && !booting { phase = .fly }
        case .fly:
            let K: CGFloat = 240, C: CGFloat = 30
            vx += (-x * K - vx * C) * dt
            vy += (-y * K - vy * C) * dt
            vs += (-(scale - 1) * K - vs * C) * dt
            x += vx * dt; y += vy * dt; scale += vs * dt
            if hypot(x, y) < 0.8 && abs(scale - 1) < 0.004 && hypot(vx, vy) < 8 {
                phase = .home; x = 0; y = 0; vx = 0; vy = 0; scale = 1; vs = 0
                onIntroDone?()
            }
        case .drag:
            let px = x, py = y
            let k = 1 - CGFloat(pow(0.0006, dtD))
            x += (tx - x) * k
            y += (ty - y) * k
            vx = (x - px) / max(dt, 0.001)
            vy = (y - py) / max(dt, 0.001)
        case .free:
            let drag = CGFloat(pow(0.07, dtD))
            vx *= drag; vy *= drag
            x += vx * dt; y += vy * dt
            let b = bounds()
            func splat(_ horizontal: Bool, _ impact: CGFloat) {
                let k = Double(min(9, impact / 160))
                if horizontal { strainV.xx -= k; strainV.yy += k * 0.6 } else { strainV.yy -= k; strainV.xx += k * 0.6 }
                if impact > 260 { Haptics.play(impact > 900 ? "medium" : "light") }
            }
            if x < b.minX { splat(true, abs(vx)); x = b.minX; vx = abs(vx) * 0.55 }
            if x > b.maxX { splat(true, abs(vx)); x = b.maxX; vx = -abs(vx) * 0.55 }
            if y < b.minY { splat(false, abs(vy)); y = b.minY; vy = abs(vy) * 0.55 }
            if y > b.maxY { splat(false, abs(vy)); y = b.maxY; vy = -abs(vy) * 0.55 }
            freeFor += dtD
            slowFor = hypot(vx, vy) < 70 ? slowFor + dtD : 0
            if slowFor > 0.45 || freeFor > 2.4 { phase = .ret }
        case .home, .ret:
            let returning = phase == .ret
            let K: CGFloat = returning ? 20 : 150
            let C: CGFloat = returning ? 7 : 7.5
            var ax = -x * K - vx * C
            var ay = -y * K - vy * C
            if returning {
                let dist = hypot(x, y)
                let sway = CGFloat(sin(clock * 7.5)) * min(1, dist / 160) * 520
                ax += (-y / (dist == 0 ? 1 : dist)) * sway
                ay += (x / (dist == 0 ? 1 : dist)) * sway
                if dist < 1.5 && hypot(vx, vy) < 10 { phase = .home }
            }
            vx += ax * dt; vy += ay * dt
            x += vx * dt; y += vy * dt
            if !returning {
                if y > 16 { y = 16 + (y - 16) * 0.35; vy *= 0.6 }
                if y < -46 { y = -46 + (y + 46) * 0.35; vy *= 0.6 }
            }
        }

        // želé deformace: podtlumená pružina tenzoru natažení
        let speed = Double(hypot(vx, vy))
        let amount = phase == .fly ? min(0.1, speed / 7000) : min(0.36, speed / 2300)
        let nx = speed > 1 ? Double(vx) / speed : 0
        let ny = speed > 1 ? Double(vy) / speed : 0
        let target = (xx: amount * (1.5 * nx * nx - 0.5), yy: amount * (1.5 * ny * ny - 0.5), xy: amount * 1.5 * nx * ny)
        let KS = 330.0, CS = 10.0
        strainV.xx += (KS * (target.xx - strain.xx) - CS * strainV.xx) * dtD
        strainV.yy += (KS * (target.yy - strain.yy) - CS * strainV.yy) * dtD
        strainV.xy += (KS * (target.xy - strain.xy) - CS * strainV.xy) * dtD
        strain.xx = max(-0.38, min(0.38, strain.xx + strainV.xx * dtD))
        strain.yy = max(-0.38, min(0.38, strain.yy + strainV.yy * dtD))
        strain.xy = max(-0.38, min(0.38, strain.xy + strainV.xy * dtD))
        let wobble = abs(strain.xx) + abs(strain.yy) + abs(strain.xy)
        excite = min(1, speed / 1400 + wobble * 2.2)
        forcedLook = speed > 140 ? (Double(vx) / speed, Double(vy) / speed) : nil
    }

    private func place() {
        let home = homePoint()
        let atHome = phase == .home
        let ramp = min(1, homeT / 1.2)
        let ease = ramp * ramp * (3 - 2 * ramp)
        let bob = atHome && !reduce ? CGFloat(sin(clock * 1.7) * 3 * ease) : 0
        tilt = atHome ? sin(clock * 1.15) * 2.5 * ease : max(-14, min(14, Double(vx) / 90))
        container.center = CGPoint(x: home.x + x, y: home.y + y + bob)
    }

    private func render(_ dt: Double, now: CFTimeInterval) {
        var f = model.frame
        let shown: MascotMood = held ? .success : mood
        let ampTable: [MascotMood: Double] = [.calm: 0.14, .progress: 0.15, .success: 0.19, .workout: 0.17, .loading: 0.17, .error: 0.2]
        let tempoTable: [MascotMood: Double] = [.calm: 0.85, .progress: 1, .success: 1.6, .workout: 1.15, .loading: 1.4, .error: 1]
        if !reduce {
            let targetAmp = (ampTable[shown] ?? 0.14) + excite * 0.13
            f.amp += (targetAmp - f.amp) * min(1, dt * (targetAmp > f.amp ? 9 : 3))
            f.t += dt * 1.35 * (tempoTable[shown] ?? 1) * (1 + excite * 1.3)
            f.clock = clock
        }
        // kam se dívat: pohyb a scroll mají přednost, pak hodnota bílkovin
        var look = (0.0, 0.0)
        if let forced = forcedLook {
            look = forced
        } else if now < scrollLookUntil {
            look = (0, scrollLookDir)
        } else if let rect = eyeRect, let parent {
            let target = CGPoint(x: rect.midX, y: rect.midY)
            let me = container.center
            if target.y > -40 && target.y < parent.bounds.height + 40 {
                let dx = Double(target.x - me.x), dy = Double(target.y - me.y)
                let len = max(1, hypot(dx, dy))
                look = (dx / len, dy / len)
            }
        }
        let k = 1 - pow(0.0004, dt)
        f.eyeX += (look.0 - f.eyeX) * k
        f.eyeY += (look.1 - f.eyeY) * k
        f.mood = shown
        // deformace: squash (uvnitř) → želé natažení → velikost a náklon (vně), jako vnořené transformace na webu
        let q = squashFrame(now)
        let bodyHeight = 78.0 * 196 / 210
        let squashT = CGAffineTransform(scaleX: q.sx, y: q.sy)
            .concatenating(CGAffineTransform(rotationAngle: q.rot * .pi / 180))
            .concatenating(CGAffineTransform(translationX: 0, y: q.ty * bodyHeight))
        let e = strain
        let strainT = CGAffineTransform(a: 1 + e.xx, b: e.xy, c: e.xy, d: 1 + e.yy, tx: 0, ty: 0)
        let size = scale * appear
        let outer = CGAffineTransform(scaleX: size, y: size).concatenating(CGAffineTransform(rotationAngle: tilt * .pi / 180))
        f.shape = squashT.concatenating(strainT).concatenating(outer)
        f.haloScale = Double(size)
        model.frame = f
    }
}


/// Kulaté skleněné tlačítko (iOS 26), jinak jemný obrys.
struct CircleGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.clear.interactive(), in: .circle)
        } else {
            content.overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        }
    }
}
