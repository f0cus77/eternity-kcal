import SwiftUI

/// Stuha z teček, která se vlní kolem koule. Ukazuje se, když AI počítá jídlo.
/// Tvar podle stavu „composing“ z knihovny thinking-orbs (MIT, © 2026 Jakub Antalik), viz THIRD-PARTY.md.
struct RibbonOrb: View {
    var size: CGFloat = 104
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { time in
            let t = reduceMotion ? 0.6 : time.date.timeIntervalSinceReferenceDate * 2.34
            Canvas { ctx, canvas in
                let k = Double(canvas.width) / Ribbon.side
                for dot in Ribbon.dots(t) {
                    ctx.opacity = dot.ink
                    let r = dot.r * k
                    ctx.fill(Path(ellipseIn: CGRect(x: dot.x * k - r, y: dot.y * k - r, width: r * 2, height: r * 2)), with: .color(.ink))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Tečky v poli 64 × 64, seřazené odzadu dopředu.
enum Ribbon {
    struct Dot { var x, y, z, r, ink: Double }

    static let side = 64.0
    private static let radius = side / 2 * 0.78
    private static let scale = pow(side / 300, 0.6)
    private static let lanes = 12, segments = 44, ghosts = 38

    private static func place(_ x: Double, _ y: Double, _ z: Double) -> (Double, Double, Double) {
        let s = sin(0.3), c = cos(0.3)
        return (side / 2 + x, side / 2 - (y * c - z * s), y * s + z * c)
    }

    static func dots(_ t: Double) -> [Dot] {
        var out: [Dot] = []
        out.reserveCapacity(ghosts + lanes * segments)

        // slabý obrys celé koule
        let golden = Double.pi * (3 - 5.0.squareRoot())
        for i in 0..<ghosts {
            let y = 1 - 2 * (Double(i) + 0.5) / Double(ghosts)
            let ring = (1 - y * y).squareRoot(), a = Double(i) * golden
            let p = place(ring * cos(a) * radius, y * radius, ring * sin(a) * radius)
            let depth = (p.2 / radius + 1) / 2
            out.append(Dot(x: p.0, y: p.1, z: p.2, r: 0.8 * scale, ink: 0.22 * (0.1 + 0.22 * depth)))
        }

        // pás vedle sebe běžících řad, po kterém jdou dvě vlny
        let ts = sin(0.55), tc = cos(0.55)
        let middle = Double(lanes - 1) / 2
        for lane in 0..<lanes {
            let w = Double(lane)
            let edge = abs(w - middle) / middle
            for k in 0..<segments {
                let a = Double(k) / Double(segments) * 2 * Double.pi
                let slow = 0.16 * sin(a * 3 - t * 1.7 + w * 0.22)
                let fast = 0.07 * sin(a * 5 + t * 1.1)
                let off = (w - middle) * 0.075 + slow + fast
                let x = cos(a), y = tc * sin(a) - ts * off, z = ts * sin(a) + tc * off
                let f = radius / (x * x + y * y + z * z).squareRoot()
                let p = place(x * f, y * f, z * f)
                let depth = (p.2 / radius + 1) / 2
                let white = min(1, max(0, 0.52 - 0.44 * depth + 0.18 * edge))
                let base = (0.935 + 1.445 * depth) * scale
                let r = max(0.3, base * (1 - 0.25 * edge))
                out.append(Dot(x: p.0, y: p.1, z: p.2, r: r, ink: (1 - white) * (0.4 + 0.6 * depth)))
            }
        }
        return out.sorted { $0.z < $1.z }
    }
}
