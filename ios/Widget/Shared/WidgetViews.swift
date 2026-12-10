import SwiftUI
import WidgetKit

// Widgety Eternity: tiché, tmavé, bez barevného akcentu. Podpis = dvojitý kroužek (venku kcal, uvnitř bílkoviny).

struct TodaySnapshot: Codable {
    var date: String
    var kcal: Double
    var kcalGoal: Double
    var protein: Double
    var proteinGoal: Double
    var updated: Double

    /// Nový den: čísla od nuly, cíle zůstávají.
    func forToday(_ now: Date = Date()) -> TodaySnapshot {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .current
        guard date != f.string(from: now) else { return self }
        var copy = self
        copy.kcal = 0
        copy.protein = 0
        return copy
    }
}

extension View {
    /// Čiré Liquid Glass (iOS 26+) na tmavém pozadí widgetu. V Čirém/tónovaném vzhledu plochy je pozadí
    /// samo systémové sklo a sklo ve skle by zčernalo – tam jen jemná bílá plocha, ať sklo prosvítá.
    func clearGlass<S: InsettableShape>(_ shape: S) -> some View { modifier(ClearGlass(shape: shape)) }
}

/// Jen náhledová appka: napodobí Čirý vzhled plochy (skutečný režim nastavuje iOS).
struct ForceAccentedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var forceAccented: Bool {
        get { self[ForceAccentedKey.self] }
        set { self[ForceAccentedKey.self] = newValue }
    }
}

struct ClearGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.forceAccented) private var forceAccented

    func body(content: Content) -> some View {
        if mode == .accented || forceAccented {
            content.background(Color.white.opacity(0.14), in: shape).overlay { shape.strokeBorder(Color.white.opacity(0.22)) }
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.clear, in: shape)
        } else {
            content.background(WTheme.tile, in: shape).overlay { shape.strokeBorder(Color.white.opacity(0.08)) }
        }
    }
}

enum WTheme {
    static let bg = Color(red: 0.075, green: 0.071, blue: 0.090)        // #131217 jako appka
    static let muted = Color.white.opacity(0.62)                        // jako #9c97a5 na tmavém, čitelné i na skle
    static let track = Color.white.opacity(0.10)
    static let tile = Color.white.opacity(0.07)
}

func czNumber(_ value: Double) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.locale = Locale(identifier: "cs_CZ")
    f.maximumFractionDigits = 0
    return f.string(from: NSNumber(value: value.rounded())) ?? "\(Int(value))"
}

struct Rings: View {
    let kcal: Double
    let protein: Double
    var size: CGFloat = 104
    var line: CGFloat = 10

    var body: some View {
        ZStack {
            ring(progress: kcal, color: .white, inset: 0, accent: true)
            ring(progress: protein, color: .white.opacity(0.55), inset: line + 4, accent: false)
        }
        .frame(width: size, height: size)
    }

    private func ring(progress: Double, color: Color, inset: CGFloat, accent: Bool) -> some View {
        ZStack {
            Circle().stroke(WTheme.track, lineWidth: line)
            if progress > 0.005 {
                Circle()
                    .trim(from: 0, to: min(1, progress))
                    .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable(accent)
            }
        }
        .padding(inset + line / 2)
    }
}

struct ProgressSmallView: View {
    let snap: TodaySnapshot?
    var detail: String? = nil

    var body: some View {
        if let s = snap?.forToday() {
            let left = s.kcalGoal - s.kcal
            VStack(spacing: 8) {
                ZStack {
                    Rings(kcal: s.kcal / max(1, s.kcalGoal), protein: s.protein / max(1, s.proteinGoal), size: 108, line: 9)
                    VStack(spacing: 0) {
                        Text(czNumber(abs(left)))
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .widgetAccentable()
                            .monospacedDigit()
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        Text(left >= 0 ? "zbývá" : "přes cíl")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(WTheme.muted)
                    }
                    .frame(width: 52)
                }
                Text("\(czNumber(s.protein)) / \(czNumber(s.proteinGoal)) g bílkovin")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WTheme.muted)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        } else {
            UnavailableView(detail: detail)
        }
    }
}

struct ProgressMediumView: View {
    let snap: TodaySnapshot?
    var detail: String? = nil

    var body: some View {
        if let s = snap?.forToday() {
            HStack(spacing: 18) {
                ZStack {
                    Rings(kcal: s.kcal / max(1, s.kcalGoal), protein: s.protein / max(1, s.proteinGoal), size: 116, line: 9)
                    VStack(spacing: 0) {
                        Text(czNumber(abs(s.kcalGoal - s.kcal)))
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .widgetAccentable()
                            .monospacedDigit()
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        Text(s.kcal <= s.kcalGoal ? "zbývá" : "přes cíl")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(WTheme.muted)
                    }
                    .frame(width: 58)
                }
                VStack(alignment: .leading, spacing: 14) {
                    Bar(title: "Kalorie", value: s.kcal, goal: s.kcalGoal, unit: "kcal", color: .white)
                    Bar(title: "Bílkoviny", value: s.protein, goal: s.proteinGoal, unit: "g", color: .white.opacity(0.55))
                }
            }
        } else {
            UnavailableView(detail: detail)
        }
    }
}

struct Bar: View {
    let title: String
    let value: Double
    let goal: Double
    let unit: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(WTheme.muted)
                Spacer(minLength: 4)
                Text("\(czNumber(value)) / \(czNumber(goal)) \(unit)")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(WTheme.track)
                    Capsule().fill(color).frame(width: max(8, geo.size.width * min(1, value / max(1, goal))))
                        .widgetAccentable(title == "Kalorie")
                }
            }
            .frame(height: 8)
        }
    }
}

struct UnavailableView: View {
    var detail: String? = nil

    var body: some View {
        VStack(spacing: 8) {
            Rings(kcal: 0, protein: 0, size: 64, line: 7)
            Text("Otevři Eternity")
                .font(.system(size: 13, weight: .semibold))
            Text("a widget načte dnešek")
                .font(.system(size: 11))
                .foregroundStyle(WTheme.muted)
            if let detail {
                // diagnostika sdíleného kontejneru (App Group) – kvůli podepisování mimo App Store
                Text(detail).font(.system(size: 8, design: .monospaced)).foregroundStyle(WTheme.muted.opacity(0.8)).lineLimit(2)
            }
        }
        .multilineTextAlignment(.center)
    }
}

enum QuickMode: String, CaseIterable {
    case text, photo, label
    var title: String { self == .text ? "Text" : self == .photo ? "Foto" : "Etiketa" }
    var icon: String { self == .text ? "text.cursor" : self == .photo ? "camera.fill" : "text.viewfinder" }
    var url: URL { URL(string: "eternity://log/\(rawValue)")! }
}

struct QuickMediumView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Zapsat jídlo")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WTheme.muted)
            HStack(spacing: 10) {
                ForEach(QuickMode.allCases, id: \.self) { mode in
                    Link(destination: mode.url) {
                        VStack(spacing: 8) {
                            Image(systemName: mode.icon).font(.system(size: 22, weight: .semibold)).widgetAccentable()
                            Text(mode.title).font(.system(size: 13, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clearGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
            }
        }
    }
}

struct QuickSmallView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .widgetAccentable()
                .frame(width: 46, height: 46)
                .clearGlass(Circle())
            Spacer(minLength: 0)
            Text("Zapsat jídlo").font(.system(size: 16, weight: .bold))
            Text("text, foto nebo etiketa")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(WTheme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
