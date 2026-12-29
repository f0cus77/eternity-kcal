import SwiftUI
import UIKit

extension Color {
    static let ground = Color(hex: 0x08080a)
    static let surface = Color(hex: 0x131316)
    static let track = Color(hex: 0x212126)
    static let ink = Color(hex: 0xf4f4f6)
    static let muted = Color(hex: 0x9b9aa2)
    static let line = Color.white.opacity(0.1)
}

extension Font {
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom("Outfit-Bold", size: size, relativeTo: style)
    }
}

/// Parametry spuštění pro snímky a testy.
enum Launch {
    static let args = ProcessInfo.processInfo.arguments
    static func has(_ flag: String) -> Bool { args.contains(flag) }
    static func value(_ flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
    static let demo = value("-demo")
}

/// Snímky jedou s pevným datem (čtvrtek 17. 12. 2026, 18:00), ať jsou vždycky stejné.
enum AppClock {
    static var now: Date {
        guard Launch.demo != nil else { return Date() }
        return Day.parse("2026-12-17").addingTimeInterval(6 * 3600)
    }
}

/// Číslo s nejvýš jedním desetinným místem: 22,8 · 100
func num(_ value: Double, _ digits: Int = 1) -> String {
    let v = digits == 0 ? jsRound(value) : value
    return v.formatted(.number.precision(.fractionLength(0...digits)).locale(Locale(identifier: "cs_CZ")))
}

/// Změna se znaménkem: +0,3 / −0,4 / 0,0
func delta(_ value: Double) -> String {
    let rounded = (value * 10).rounded() / 10
    let body = cz(abs(rounded), 1)
    return rounded > 0 ? "+\(body)" : rounded < 0 ? "−\(body)" : body
}

func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
    n == 1 ? one : (2...4).contains(n) ? few : many
}
