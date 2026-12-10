import WidgetKit
import SwiftUI

// Data posílá appka (web → plugin syncToday) do sdíleného kontejneru. Sideloadly skupinu přejmenuje
// na group.app.eternity.kcal.<TÝM>, proto se skutečné jméno čte z vlastního podpisového profilu.
enum SharedStore {
    static let base = "group.app.eternity.kcal"

    static var suite: String {
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: url),
           let start = data.range(of: Data("<?xml".utf8)),
           let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
           let plist = try? PropertyListSerialization.propertyList(from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
           let ent = plist["Entitlements"] as? [String: Any],
           let groups = ent["com.apple.security.application-groups"] as? [String],
           // Impactor přidá i vlastní skupinu každého bundlu (…kcal.widget.TÝM); společná je ta nejkratší
           let match = groups.filter({ $0.hasPrefix(base) }).min(by: { $0.count < $1.count }) {
            return match
        }
        return base
    }

    static var status: String {
        let name = suite
        let ok = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) != nil
        return "\(name.replacingOccurrences(of: base, with: "…")) · \(ok ? "OK" : "bez kontejneru")"
    }

    static func load() -> TodaySnapshot? {
        guard let data = UserDefaults(suiteName: suite)?.data(forKey: "today") else { return nil }
        return try? JSONDecoder().decode(TodaySnapshot.self, from: data)
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let snap: TodaySnapshot?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), snap: TodaySnapshot(date: "", kcal: 1240, kcalGoal: 2250, protein: 86, proteinGoal: 140, updated: 0))
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Entry(date: Date(), snap: SharedStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
        // o půlnoci nový den (nuly), jinak obnovu spouští appka po každém zápisu
        let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 1), matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: [Entry(date: now, snap: SharedStore.load())], policy: .after(midnight)))
    }
}

struct ProgressWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        Group {
            switch family {
            case .systemMedium: ProgressMediumView(snap: entry.snap, detail: SharedStore.status)
            case .accessoryCircular:
                if let s = entry.snap?.forToday() {
                    Gauge(value: min(1, s.kcal / max(1, s.kcalGoal))) {
                        Text("kcal")
                    } currentValueLabel: {
                        Text(czNumber(max(0, s.kcalGoal - s.kcal))).monospacedDigit()
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                } else {
                    Image(systemName: "fork.knife")
                }
            default: ProgressSmallView(snap: entry.snap, detail: SharedStore.status)
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) { WTheme.bg }
        .widgetURL(URL(string: "eternity://open"))
    }
}

struct ProgressWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "EternityProgress", provider: Provider()) { entry in
            ProgressWidgetView(entry: entry)
        }
        .configurationDisplayName("Dnešek")
        .description("Kolik kcal a bílkovin máš za sebou a kolik zbývá.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

struct QuickWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .systemMedium {
                QuickMediumView()
            } else {
                QuickSmallView().widgetURL(QuickMode.text.url)
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) { WTheme.bg }
    }
}

struct QuickWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "EternityQuickLog", provider: Provider()) { _ in
            QuickWidgetView()
        }
        .configurationDisplayName("Rychle zapsat")
        .description("Zápis jídla na jedno klepnutí: text, foto nebo etiketa.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct EternityWidgets: WidgetBundle {
    var body: some Widget {
        ProgressWidget()
        QuickWidget()
    }
}
