import SwiftUI
import UIKit
import Capacitor
import WebKit
import PhotosUI
import VisionKit
import WidgetKit
import UserNotifications

// Eternity – nativní vrstva nad webem (hybrid).
// Web zůstává celý (maskot, výpočty, ukládání). Swift přidává jen skutečné iOS 26 prvky:
// panely (sheets) s Liquid Glass, slidery, krokovače, kolečko váhy, skleněná tlačítka a haptiku.
// Panely jen vracejí hodnoty, ukládá je dál web – logika se nerozdvojí.
// Celé je to v tomhle souboru, protože už je v Xcode projektu (nový soubor by šlo přidat jen přes Xcode).

// MARK: - Most

final class EternityBridgeViewController: CAPBridgeViewController {
    private let native = EternityNativePlugin()

    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        bridge?.registerPluginInstance(native)
        // Capacitor ve výchozím stavu vypíná pružné odražení scrollu; nativní appka ho má mít
        if let scrollView = webView?.scrollView {
            scrollView.bounces = true
            scrollView.alwaysBounceVertical = true
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // jen pro screenshoty ze simulátoru: `-nativeDemo home|goals|weight|steps|grams`
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-nativeDemo"), index + 1 < args.count {
            let kind = args[index + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                guard let self else { return }
                if kind != "home" {
                    let shown = kind.hasPrefix("compose") ? "compose" : kind
                    self.native.show(kind: shown, params: EternityNativePlugin.demoParams(kind), dark: true, from: self) { _ in }
                }
            }
        }
    }
}

public struct CapacitorView: UIViewControllerRepresentable {
    public func makeUIViewController(context: Context) -> CAPBridgeViewController {
        EternityBridgeViewController()
    }

    public func updateUIViewController(_ vc: CAPBridgeViewController, context: Context) {}
}

// MARK: - Plugin pro web (Capacitor.Plugins.EternityNative)

@objc(EternityNativePlugin)
public class EternityNativePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "EternityNativePlugin"
    public let jsName = "EternityNative"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "present", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "haptic", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setBar", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setGlass", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "analysisResult", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "syncToday", returnType: CAPPluginReturnPromise)
    ]

    override public func load() {
        // klepnutí na widget Rychle zapsat nebo na připomínku → web otevře okno Zapsat jídlo
        NotificationCenter.default.addObserver(forName: QuickLog.notification, object: nil, queue: .main) { [weak self] _ in
            self?.flushQuickLog()
        }
        flushQuickLog()
    }

    private static var reportedWidget = false

    /// Jednou za spuštění: appka nemá sdílený kontejner, takže widget Dnešek data neuvidí.
    private func reportWidgetProblem() {
        guard !Self.reportedWidget, let vc = bridge?.viewController else { return }
        Self.reportedWidget = true
        var top: UIViewController = vc
        while let next = top.presentedViewController { top = next }
        let alert = UIAlertController(
            title: "Widget Dnešek nemá data",
            message: "Podpis appky nedal sdílený kontejner (App Group), takže widget čísla neuvidí. Nahraj Eternity přes Impactor místo Sideloadly. \(SharedStore.status)",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        top.present(alert, animated: true)
    }

    private func flushQuickLog() {
        guard let mode = QuickLog.take() else { return }
        notifyListeners("quickLog", data: ["mode": mode], retainUntilConsumed: true)
    }

    /// Web po každé změně pošle dnešní součty: zapíšou se pro widget a přeplánují se připomínky.
    @objc func syncToday(_ call: CAPPluginCall) {
        let params = Self.params(of: call)
        let snapshot = TodaySnapshot(
            date: params["date"] as? String ?? "",
            kcal: P.num(params, "kcal") ?? 0, kcalGoal: P.num(params, "kcalGoal") ?? 0,
            protein: P.num(params, "protein") ?? 0, proteinGoal: P.num(params, "proteinGoal") ?? 0,
            updated: Date().timeIntervalSince1970)
        let lastMeal = P.num(params, "lastMealAt").map { Date(timeIntervalSince1970: $0 / 1000) }
        let remind = (params["reminders"] as? Bool) ?? true
        DispatchQueue.main.async {
            let shared = SharedStore.save(snapshot)
            if !shared { self.reportWidgetProblem() }
            WidgetCenter.shared.reloadAllTimelines()
            Reminders.reschedule(lastMeal: lastMeal, enabled: remind)
            call.resolve(["shared": shared, "status": SharedStore.status])
        }
    }

    // AI analýzu dělá web (stejné /api/analyze jako dosud); nativní okno na odpověď čeká tady
    private var pendingAnalyses: [String: CheckedContinuation<[String: Any], Never>] = [:]

    @MainActor
    func analyze(_ request: [String: Any]) async -> [String: Any] {
        let requestId = UUID().uuidString
        var data = request
        data["requestId"] = requestId
        return await withCheckedContinuation { continuation in
            pendingAnalyses[requestId] = continuation
            notifyListeners("analyze", data: data)
            // pojistka: když web do 90 s neodpoví, okno nezůstane viset
            DispatchQueue.main.asyncAfter(deadline: .now() + 90) { [weak self] in
                if let waiting = self?.pendingAnalyses.removeValue(forKey: requestId) {
                    waiting.resume(returning: ["ok": false, "error": "Analýza trvá moc dlouho. Zkus to znovu."])
                }
            }
        }
    }

    @objc func analysisResult(_ call: CAPPluginCall) {
        let params = Self.params(of: call)
        DispatchQueue.main.async {
            if let id = params["requestId"] as? String, let waiting = self.pendingAnalyses.removeValue(forKey: id) {
                waiting.resume(returning: params)
            }
            call.resolve()
        }
    }

    lazy var glassLayer = GlassLayer { [weak self] id in
        Haptics.play("light")
        self?.notifyListeners("glassTap", data: ["id": id])
    }

    /// Web posílá polohy tlačítek s data-glass (souřadnice dokumentu) → nativní sklo ve scrollu WKWebView.
    @objc func setGlass(_ call: CAPPluginCall) {
        let params = Self.params(of: call)
        let visible = (params["visible"] as? Bool) ?? true
        let dark = (params["dark"] as? Bool) ?? true
        let items: [GlassItem] = ((params["items"] as? [Any]) ?? []).compactMap { raw in
            guard let d = raw as? [String: Any], let id = d["id"] as? String else { return nil }
            return GlassItem(
                id: id, kind: d["kind"] as? String ?? "pill",
                frame: CGRect(x: P.num(d, "x") ?? 0, y: P.num(d, "y") ?? 0, width: P.num(d, "w") ?? 0, height: P.num(d, "h") ?? 0),
                label: d["label"] as? String, sub: d["sub"] as? String, icon: d["icon"] as? String, on: (d["on"] as? Bool) ?? false)
        }
        var dock: CGRect?
        if let d = params["dock"] as? [String: Any] {
            dock = CGRect(x: P.num(d, "x") ?? 0, y: P.num(d, "y") ?? 0, width: P.num(d, "w") ?? 0, height: P.num(d, "h") ?? 0)
        }
        DispatchQueue.main.async {
            guard let webView = self.bridge?.webView else { return call.resolve() }
            self.glassLayer.update(items: items, visible: visible, dark: dark, dock: dock, in: webView)
            call.resolve()
        }
    }

    private var barHosts: [UIViewController] = []

    static func params(of call: CAPPluginCall) -> [String: Any] {
        var out: [String: Any] = [:]
        for (key, value) in call.jsObjectRepresentation { out[key] = value }
        return out
    }

    @objc func present(_ call: CAPPluginCall) {
        let params = Self.params(of: call)
        let kind = params["kind"] as? String ?? ""
        let dark = (params["dark"] as? Bool) ?? true
        DispatchQueue.main.async {
            guard let presenter = self.bridge?.viewController else { return call.reject("Chybí view controller") }
            self.show(kind: kind, params: params, dark: dark, from: presenter) { result in
                call.resolve(result)
            }
        }
    }

    @objc func haptic(_ call: CAPPluginCall) {
        let style = call.getString("style") ?? "light"
        DispatchQueue.main.async {
            Haptics.play(style)
            call.resolve()
        }
    }

    @objc func setBar(_ call: CAPPluginCall) {
        let visible = call.getBool("visible") ?? true
        let dark = call.getBool("dark") ?? true
        DispatchQueue.main.async {
            guard let vc = self.bridge?.viewController else { return call.resolve() }
            self.showBar(visible: visible, dark: dark, on: vc)
            call.resolve()
        }
    }

    // MARK: Panely

    func show(kind: String, params: [String: Any], dark: Bool, from presenter: UIViewController, completion: @escaping ([String: Any]) -> Void) {
        var top = presenter
        while let next = top.presentedViewController { top = next }

        let box = SheetResult(completion: completion)
        // neutrální akcent: bílá v tmavém motivu, téměř černá ve světlém
        let accent = dark ? Color.white : Color(red: 0.09, green: 0.08, blue: 0.11)
        let finish: ([String: Any]?) -> Void = { box.finish($0) }

        let root: AnyView
        var detents: Set<PresentationDetent> = [.medium, .large]
        switch kind {
        case "goals":
            root = AnyView(GoalsPanel(
                kcal: P.num(params, "kcal") ?? 2250,
                protein: Int(P.num(params, "protein") ?? 140),
                target: P.num(params, "target"),
                weeks: Int(P.num(params, "weeks") ?? 12),
                weight: P.num(params, "weight"),
                strengthKcal: Int(P.num(params, "strengthKcal") ?? 0),
                finish: finish))
            // pod plnou výškou zůstává panel plovoucí a skleněný (iOS 26 dává plné výšce neprůhledné pozadí)
            detents = [.fraction(0.86), .large]
        case "weight":
            root = AnyView(WeightPanel(value: P.num(params, "value") ?? 75, finish: finish))
        case "steps":
            root = AnyView(StepsPanel(value: P.num(params, "value") ?? 0, weight: P.num(params, "weight"), finish: finish))
        case "grams":
            root = AnyView(GramsPanel(
                name: params["name"] as? String ?? "Množství",
                unit: params["unit"] as? String ?? "g",
                value: P.num(params, "value") ?? 100,
                min: P.num(params, "min") ?? 5,
                max: P.num(params, "max") ?? 2000,
                step: P.num(params, "step") ?? 5,
                presets: P.nums(params, "presets"),
                proteinPerUnit: P.num(params, "proteinPerUnit") ?? 0,
                kcalPerUnit: P.num(params, "kcalPerUnit") ?? 0,
                gramsPerUnit: P.num(params, "gramsPerUnit"),
                actionLabel: params["actionLabel"] as? String,
                finish: finish))
        case "newFood":
            root = AnyView(NewFoodPanel(finish: finish))
            detents = [.fraction(0.86), .large]
        case "compose":
            root = AnyView(ComposePanel(
                start: params["start"] as? String,
                saved: ((params["saved"] as? [Any]) ?? []).compactMap(LineSpec.init),
                preview: ((params["previewLines"] as? [Any]) ?? []).compactMap(LineSpec.init),
                analyze: { [weak self] request in await self?.analyze(request) ?? ["ok": false, "error": "Appka není připravená."] },
                finish: finish))
        case "meal":
            root = AnyView(MealPanel(
                title: params["title"] as? String ?? "Jídlo",
                subtitle: params["subtitle"] as? String ?? "",
                comment: params["comment"] as? String ?? "",
                isToday: (params["isToday"] as? Bool) ?? true,
                lines: ((params["lines"] as? [Any]) ?? []).compactMap(LineSpec.init),
                finish: finish))
        default:
            completion(["cancelled": true, "error": "Neznámý panel \(kind)"])
            return
        }

        // Panel otevírá SwiftUI (.sheet) z průhledné vrstvy – jen tak jde pozadí panelu nastavit na Glass.clear.
        // (UIKit present vždy použije výchozí, mléčnější sklo systému.)
        let sheetContent = root
            .tint(accent)
            .environment(\.locale, Locale(identifier: "cs_CZ"))
            .presentationDetents(detents)
            .presentationDragIndicator(.visible)
            // pozadí panelu = výchozí systémové Liquid Glass: je opravdu průhledné (vidí stránku pod sebou)
            // a řídí se nastavením iOS Zobrazení → Liquid Glass (Clear / Tinted). Vlastní Glass.clear pozadí
            // stránku pod panelem nevidí a vyšlo by skoro plné.
        let overlay = UIHostingController(rootView: SheetPresenter(model: box.model, content: AnyView(sheetContent)) { [weak box] in
            box?.didDismiss()
        })
        overlay.view.backgroundColor = .clear
        overlay.modalPresentationStyle = .overFullScreen
        overlay.overrideUserInterfaceStyle = dark ? .dark : .light
        box.host = overlay
        Haptics.play("light")
        top.present(overlay, animated: false)
    }

    // MARK: Skleněná lišta vedle maskota

    func showBar(visible: Bool, dark: Bool, on vc: UIViewController) {
        if barHosts.isEmpty {
            let items: [(id: String, title: String, icon: String, leading: Bool)] = [
                ("week", "Týden", "calendar", true),
                ("foods", "Jídla", "fork.knife", false)
            ]
            for item in items {
                let button = BarButton(title: item.title, systemImage: item.icon) { [weak self] in
                    Haptics.play("light")
                    self?.notifyListeners("barTap", data: ["id": item.id])
                }
                let host = UIHostingController(rootView: button.tint(Color.white))
                host.sizingOptions = .intrinsicContentSize
                host.view.backgroundColor = .clear
                host.view.translatesAutoresizingMaskIntoConstraints = false
                host.view.alpha = 0
                vc.addChild(host)
                vc.view.addSubview(host.view)
                host.didMove(toParent: vc)
                // střed lišty = střed maskota (web: 13 px nad safe area + polovina 88px maskota)
                var constraints = [host.view.centerYAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.bottomAnchor, constant: -57)]
                if item.leading {
                    constraints.append(host.view.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor, constant: 20))
                } else {
                    constraints.append(host.view.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor, constant: -20))
                }
                NSLayoutConstraint.activate(constraints)
                barHosts.append(host)
            }
        }
        for host in barHosts {
            host.overrideUserInterfaceStyle = dark ? .dark : .light
            host.view.isUserInteractionEnabled = visible
            UIView.animate(withDuration: visible ? 0.28 : 0.18, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                host.view.alpha = visible ? 1 : 0
                host.view.transform = visible ? .identity : CGAffineTransform(scaleX: 0.86, y: 0.86)
            }
        }
    }

    static func demoLine(_ key: String, _ name: String, _ amount: Double) -> [String: Any] {
        ["key": key, "name": name, "unit": "g", "amount": amount, "min": 5, "max": 2000, "step": 5,
         "presets": [50, 100, 150, 200, 250, 300], "proteinPerUnit": 0.25, "kcalPerUnit": 1.4]
    }

    static func demoParams(_ kind: String) -> [String: Any] {
        switch kind {
        case "goals": return ["kcal": 2250, "protein": 140, "target": 78.0, "weeks": 12, "weight": 82.4, "strengthKcal": 380]
        case "weight": return ["value": 82.4]
        case "steps": return ["value": 8500, "weight": 82.4]
        case "compose": return ["saved": [demoLine("a", "Kuřecí prsa, syrová", 100), demoLine("b", "Tvaroh s ovocem", 250)]]
        case "composeFoto": return ["start": "demo-foto"]
        case "composeMissing": return ["start": "demo-missing"]
        case "composeResult": return ["previewLines": [demoLine("r1", "Kuřecí prsa, pečená", 200), demoLine("r2", "Rýže jasmínová, vařená", 150)]]
        case "meal": return ["title": "Kuřecí prsa, rýže", "subtitle": "středa 9. prosince 12:40", "comment": "Hodně bílkovin, rýže drží energii.", "isToday": true,
                             "lines": [demoLine("m1", "Kuřecí prsa, pečená", 200), demoLine("m2", "Rýže jasmínová, vařená", 150)]]
        case "web": return [:]
        default: return ["name": "Kuřecí prsa, syrová", "unit": "g", "value": 150, "min": 5, "max": 2000, "step": 5,
                         "presets": [50, 100, 150, 200, 250, 300], "proteinPerUnit": 0.228, "kcalPerUnit": 1.02, "actionLabel": "Zapsat"]
        }
    }
}

// MARK: - Pomocníci

enum P {
    static func num(_ params: [String: Any], _ key: String) -> Double? {
        if let n = params[key] as? NSNumber { return n.doubleValue }
        if let d = params[key] as? Double { return d }
        if let i = params[key] as? Int { return Double(i) }
        return nil
    }

    static func nums(_ params: [String: Any], _ key: String) -> [Double] {
        guard let list = params[key] as? [Any] else { return [] }
        return list.compactMap { ($0 as? NSNumber)?.doubleValue ?? ($0 as? Double) }
    }
}

enum Haptics {
    static func play(_ style: String) {
        switch style {
        case "success": UINotificationFeedbackGenerator().notificationOccurred(.success)
        case "error": UINotificationFeedbackGenerator().notificationOccurred(.error)
        case "selection": UISelectionFeedbackGenerator().selectionChanged()
        case "medium": UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case "soft": UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        default: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

/// Čísla po česku: 2 250, 82,4
func cz(_ value: Double, _ fraction: Int = 0) -> String {
    value.formatted(.number.precision(.fractionLength(fraction)).locale(Locale(identifier: "cs_CZ")))
}

/// Výsledek panelu: zavolá se jednou – tlačítkem, nebo stažením panelu dolů (= zrušeno).
final class SheetModel: ObservableObject {
    @Published var shown = false
}

/// Průhledná vrstva, která panel otevře přes SwiftUI .sheet a po zavření zmizí.
struct SheetPresenter: View {
    @ObservedObject var model: SheetModel
    let content: AnyView
    let onDismiss: () -> Void

    var body: some View {
        Color.clear
            .ignoresSafeArea()
            .sheet(isPresented: $model.shown, onDismiss: onDismiss) { content }
            .onAppear { model.shown = true }
    }
}

/// Výsledek panelu: zavolá se jednou – tlačítkem, nebo stažením panelu dolů (= zrušeno).
final class SheetResult: NSObject {
    private let completion: ([String: Any]) -> Void
    let model = SheetModel()
    var host: UIViewController?
    private var done = false
    private var output: [String: Any] = ["cancelled": true]

    init(completion: @escaping ([String: Any]) -> Void) {
        self.completion = completion
    }

    func finish(_ result: [String: Any]?) {
        guard !done else { return }
        done = true
        Haptics.play(result != nil ? "success" : "soft")
        var out: [String: Any] = ["cancelled": result == nil]
        result?.forEach { out[$0.key] = $0.value }
        output = out
        model.shown = false
    }

    /// panel dojel dolů (tlačítkem i stažením) → schovat vrstvu a ohlásit výsledek
    func didDismiss() {
        host?.dismiss(animated: false)
        host = nil
        done = true
        completion(output)
    }
}

/// Velké číslo nahoře v panelu – plynule přetáčí číslice.
struct HeroNumber: View {
    let value: Double
    let text: String
    let caption: String

    var body: some View {
        VStack(spacing: 2) {
            Text(text)
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: value))
                .animation(.snappy(duration: 0.22), value: value)
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }
}

/// Liquid Glass jen na iOS 26+ (tvůj iPhone); starší iOS dostane běžná systémová tlačítka.
extension View {
    @ViewBuilder func glassButton(prominent: Bool = false) -> some View {
        self.simultaneousGesture(TapGesture().onEnded { Haptics.play(prominent ? "medium" : "light") })
            .glassButtonStyle(prominent: prominent)
    }

    @ViewBuilder func glassButtonStyle(prominent: Bool) -> some View {
        if #available(iOS 26.0, *) {
            // neutrální tint (bílá / téměř černá) → text na výrazném skle v opačné barvě, jinak by splynul
            // běžná tlačítka: varianta .clear (průhlednější, víc láme okraje – jako nastavení „Clear“ v iOS)
            if prominent { self.buttonStyle(.glassProminent).foregroundStyle(Color(uiColor: .systemBackground)) } else { self.buttonStyle(.bordered).buttonBorderShape(.capsule) }
        } else {
            if prominent { self.buttonStyle(.borderedProminent).foregroundStyle(Color(uiColor: .systemBackground)) } else { self.buttonStyle(.bordered) }
        }
    }
}

/// Skupina skleněných prvků – na iOS 26 se sousední sklo slévá a přelévá (GlassEffectContainer).
struct GlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}

/// Skleněné tlačítko předvolby; vybraná je plná (glassProminent).
struct PresetButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(title, action: action).glassButton(prominent: selected)
    }
}

struct BarButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 4)
                .padding(.vertical, 6)
        }
        .glassButton()
        .controlSize(.large)
    }
}

// MARK: - Cíle

struct GoalsPanel: View {
    @State private var kcal: Double
    @State private var protein: Int
    @State private var targetText: String
    @State private var weeks: Int
    let weight: Double?
    let strengthKcal: Int
    let finish: ([String: Any]?) -> Void

    init(kcal: Double, protein: Int, target: Double?, weeks: Int, weight: Double?, strengthKcal: Int, finish: @escaping ([String: Any]?) -> Void) {
        _kcal = State(initialValue: min(4000, max(500, (kcal / 50).rounded() * 50)))
        _protein = State(initialValue: protein)
        _targetText = State(initialValue: target.map { cz($0, 1) } ?? "")
        _weeks = State(initialValue: max(1, weeks))
        self.weight = weight
        self.strengthKcal = strengthKcal
        self.finish = finish
    }

    private var target: Double? { Double(targetText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) }
    private var hasTarget: Bool { !targetText.trimmingCharacters(in: .whitespaces).isEmpty }
    private var targetValid: Bool { !hasTarget || (target.map { $0 >= 30 && $0 <= 300 } ?? false) }

    private var note: String {
        if !targetValid { return "Cílová váha mezi 30 a 300 kg, nebo nech prázdné." }
        guard hasTarget, let target else { return "Bez cílové váhy počítá chytrý cíl s −0,5 kg týdně." }
        guard let weight else { return "Tempo spočítám po zapsání váhy." }
        let perWeek = abs(weight - target) / Double(weeks)
        return "Z \(cz(weight, 1)) kg na \(cz(target, 1)) kg, to je \(cz(perWeek, 1)) kg týdně."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HeroNumber(value: kcal, text: cz(kcal), caption: "kcal denně")
                    Slider(value: snapped($kcal, step: 50), in: 500...4000) {
                        Text("Denní cíl kalorií")
                    } minimumValueLabel: {
                        Text("500").font(.caption).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text("4 000").font(.caption).foregroundStyle(.secondary)
                    }
                    .sensoryFeedback(.selection, trigger: kcal)
                } footer: {
                    Text(strengthKcal > 0 ? "Cíl pro běžný den. Silový trénink přidá +\(strengthKcal) kcal, kroky podle počtu." : "Cíl pro běžný den. Trénink a kroky se přičtou zvlášť.")
                }

                Section("Bílkoviny") {
                    Stepper(value: $protein, in: 20...400, step: 5) {
                        LabeledContent("Denně", value: "\(protein) g").monospacedDigit()
                    }
                    .sensoryFeedback(.selection, trigger: protein)
                }

                Section {
                    LabeledContent("Cílová váha") {
                        HStack(spacing: 6) {
                            TextField("–", text: $targetText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 90)
                            Text("kg").foregroundStyle(.secondary)
                        }
                    }
                    Stepper(value: $weeks, in: 1...104) {
                        LabeledContent("Za kolik týdnů", value: "\(weeks)").monospacedDigit()
                    }
                    .disabled(!hasTarget)
                    .sensoryFeedback(.selection, trigger: weeks)
                } header: {
                    Text("Cíl váhy")
                } footer: {
                    Text(note).foregroundStyle(targetValid ? Color.secondary : Color.red)
                }
            }
            .navigationTitle("Cíle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zrušit", systemImage: "xmark") { finish(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Uložit", systemImage: "checkmark") {
                        var out: [String: Any] = ["kcal": Int(kcal), "protein": protein, "weeks": weeks]
                        if hasTarget, let target { out["target"] = (target * 10).rounded() / 10 }
                        finish(out)
                    }
                    .glassButton(prominent: true)
                    .disabled(!targetValid || protein <= 0)
                }
            }
        }
    }
}

// MARK: - Váha (iOS kolečko)

struct WeightPanel: View {
    @State private var whole: Int
    @State private var tenth: Int
    let finish: ([String: Any]?) -> Void

    init(value: Double, finish: @escaping ([String: Any]?) -> Void) {
        let clamped = min(300, max(30, value))
        let tenths = Int((clamped * 10).rounded())
        _whole = State(initialValue: tenths / 10)
        _tenth = State(initialValue: tenths % 10)
        self.finish = finish
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                HStack(spacing: 0) {
                    Picker("Kilogramy", selection: $whole) {
                        ForEach(30...300, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 110)
                    Text(",").font(.title.weight(.semibold))
                    Picker("Desetiny", selection: $tenth) {
                        ForEach(0...9, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 70)
                    Text("kg").font(.title3.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 6)
                }
                .font(.title2.weight(.semibold))
                .sensoryFeedback(.selection, trigger: whole * 10 + tenth)

                Text("Ideálně ráno po probuzení. Trend počítám z průměru, denní výkyvy nevadí.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
            .navigationTitle("Dnešní váha")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zrušit", systemImage: "xmark") { finish(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Uložit", systemImage: "checkmark") { finish(["value": Double(whole) + Double(tenth) / 10]) }
                        .glassButton(prominent: true)
                }
            }
        }
    }
}

// MARK: - Kroky

struct StepsPanel: View {
    @State private var steps: Double
    let weight: Double?
    let finish: ([String: Any]?) -> Void
    private let presets: [Double] = [5000, 8000, 10000, 15000]

    init(value: Double, weight: Double?, finish: @escaping ([String: Any]?) -> Void) {
        _steps = State(initialValue: min(30000, max(0, (value / 500).rounded() * 500)))
        self.weight = weight
        self.finish = finish
    }

    /// stejný vzorec jako web (lib/activity.ts): 0,56 kcal/kg/km čisté chůze, krok 0,75 m, pod 1 000 kroků nic, na desítky
    private var bonus: Int {
        guard steps >= 1000 else { return 0 }
        let kg: Double
        if let weight, weight > 25 { kg = weight } else { kg = 75 }
        return Int((0.56 * kg * (steps * 0.75 / 1000) / 10).rounded() * 10)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                HeroNumber(value: steps, text: cz(steps), caption: bonus > 0 ? "kroků · +\(bonus) kcal" : steps > 0 ? "kroků · pod 1 000 nic navíc" : "kroků")
                Slider(value: snapped($steps, step: 500), in: 0...30000) {
                    Text("Dnešní kroky")
                } minimumValueLabel: {
                    Text("0").font(.caption).foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Text("30k").font(.caption).foregroundStyle(.secondary)
                }
                .sensoryFeedback(.selection, trigger: steps)
                GlassGroup(spacing: 10) {
                    HStack(spacing: 10) {
                        ForEach(presets, id: \.self) { preset in
                            PresetButton(title: "\(Int(preset / 1000))k", selected: steps == preset) {
                                withAnimation(.snappy) { steps = preset }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .padding(.top, 4)
            .navigationTitle("Kroky")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zrušit", systemImage: "xmark") { finish(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo", systemImage: "checkmark") { finish(["value": Int(steps)]) }
                        .glassButton(prominent: true)
                }
            }
        }
    }
}

// MARK: - Množství (gramy, ml, kusy, porce)

struct GramsPanel: View {
    let name: String
    let unit: String
    @State private var amount: Double
    let minValue: Double
    let maxValue: Double
    let step: Double
    let presets: [Double]
    let proteinPerUnit: Double
    let kcalPerUnit: Double
    let gramsPerUnit: Double?
    let actionLabel: String?
    let finish: ([String: Any]?) -> Void

    init(name: String, unit: String, value: Double, min minValue: Double, max maxValue: Double, step: Double, presets: [Double], proteinPerUnit: Double, kcalPerUnit: Double, gramsPerUnit: Double?, actionLabel: String?, finish: @escaping ([String: Any]?) -> Void) {
        self.name = name
        self.unit = unit
        _amount = State(initialValue: Swift.min(maxValue, Swift.max(minValue, value)))
        self.minValue = minValue
        self.maxValue = maxValue
        self.step = step
        self.presets = presets
        self.proteinPerUnit = proteinPerUnit
        self.kcalPerUnit = kcalPerUnit
        self.gramsPerUnit = gramsPerUnit
        self.actionLabel = actionLabel
        self.finish = finish
    }

    private var fraction: Int { step < 1 ? 1 : 0 }

    private func label(_ value: Double) -> String {
        switch unit {
        case "ks": return "\(cz(value, fraction)) ks"
        case "×": return "\(cz(value, fraction))×"
        default: return "\(cz(value, 0)) \(unit)"
        }
    }

    /// slider přes 2 000 g by byl moc hrubý → rozsah slideru do 600 (víc přes krokovač a předvolby)
    private var sliderMax: Double {
        (unit == "g" || unit == "ml") ? Swift.min(maxValue, Swift.max(600, amount)) : maxValue
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HeroNumber(value: amount, text: label(amount), caption: gramsPerUnit.map { "\(cz(amount * $0, 0)) g" } ?? " ")

                HStack(spacing: 28) {
                    VStack(spacing: 0) {
                        Text("\(cz(amount * proteinPerUnit, 1)) g").font(.title3.weight(.semibold)).monospacedDigit()
                            .contentTransition(.numericText(value: amount))
                        Text("bílkovin").font(.caption).foregroundStyle(.secondary)
                    }
                    VStack(spacing: 0) {
                        Text(cz(amount * kcalPerUnit, 0)).font(.title3.weight(.semibold)).monospacedDigit()
                            .contentTransition(.numericText(value: amount))
                        Text("kcal").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .animation(.snappy(duration: 0.2), value: amount)

                HStack(spacing: 12) {
                    Slider(value: snapped($amount, step: step), in: minValue...sliderMax)
                        .sensoryFeedback(.selection, trigger: amount)
                    Stepper("Množství", value: $amount, in: minValue...maxValue, step: step).labelsHidden()
                }

                if !presets.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        GlassGroup(spacing: 8) {
                            HStack(spacing: 8) {
                                ForEach(presets, id: \.self) { preset in
                                    PresetButton(title: label(preset), selected: amount == preset) {
                                        withAnimation(.snappy) { amount = preset }
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .scrollClipDisabled()
                }

                if let actionLabel {
                    Button {
                        finish(["value": amount, "action": "log"])
                    } label: {
                        Text("\(actionLabel) \(label(amount))")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .glassButton(prominent: true)
                    .controlSize(.large)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .padding(.top, 4)
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zrušit", systemImage: "xmark") { finish(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hotovo", systemImage: "checkmark") { finish(["value": amount, "action": "set"]) }
                }
            }
        }
    }
}

// MARK: - Průhledné (clear) pozadí panelů

struct ClearSheetBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.presentationBackground {
                Rectangle().fill(Color.clear).glassEffect(.clear, in: .rect)
            }
        } else {
            content
        }
    }
}

// MARK: - Nativní sklo nad webovými tlačítky

struct GlassItem: Equatable {
    let id: String
    let kind: String
    let frame: CGRect
    let label: String?
    let sub: String?
    let icon: String?
    let on: Bool
}

struct GlassItemView: View {
    let item: GlassItem
    let tap: () -> Void

    private var radius: CGFloat {
        switch item.kind {
        case "tile": return 18
        case "circle": return item.frame.height / 2
        default: return item.frame.height / 2
        }
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case "circle":
            Image(systemName: item.icon ?? "plus").font(.system(size: 19, weight: .medium))
        case "tile":
            HStack(spacing: 10) {
                Image(systemName: item.icon ?? "circle")
                    .font(.system(size: 20, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.label ?? "").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    if let sub = item.sub {
                        Text(sub).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
        default:
            HStack(spacing: 6) {
                if let icon = item.icon { Image(systemName: icon).font(.system(size: 13, weight: .semibold)) }
                Text(item.label ?? "").font(.system(size: 14, weight: .semibold)).lineLimit(1)
            }
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 10)
        }
    }

    var body: some View {
        Button(action: tap) {
            content
                .foregroundStyle(item.on ? Color.primary : Color.primary.opacity(0.92))
                .frame(width: item.frame.width, height: item.frame.height)
                .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        .buttonStyle(.plain)
        .modifier(GlassShape(radius: radius, on: item.on))
        .sensoryFeedback(.selection, trigger: item.on)
        .accessibilityLabel(item.label ?? item.id)
        // bez bezpečných okrajů: jinak iOS u spodní hrany posune obsah nahoru a vrátí ho až po klepnutí
        .ignoresSafeArea()
    }
}

struct GlassShape: ViewModifier {
    let radius: CGFloat
    let on: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // clear = průhledné sklo s lomem okrajů; zapnuté (trénink, kroky) jemně zbarvené
            content.glassEffect(on ? Glass.clear.tint(Color.white.opacity(0.22)).interactive() : Glass.clear.interactive(),
                                in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
    }
}

/// Obal skleněného tlačítka ve scrollView (průhlednost a klepnutí se řídí na něm, ne na hostingu SwiftUI).
final class GlassContainer: UIView {}

/// Spravuje skleněná tlačítka ve scrollView webu: scrollují s obsahem bez zpoždění, sklo láme skutečný obsah pod nimi.
final class GlassLayer: NSObject {
    private var hosts: [String: UIHostingController<GlassItemView>] = [:]
    private var boxes: [String: GlassContainer] = [:]
    private var items: [String: GlassItem] = [:]
    private let onTap: (String) -> Void
    private var dock: CGRect?
    private var visible = true
    private weak var webView: WKWebView?
    private var observation: NSKeyValueObservation?

    init(onTap: @escaping (String) -> Void) {
        self.onTap = onTap
    }

    func update(items newItems: [GlassItem], visible: Bool, dark: Bool, dock: CGRect?, in webView: WKWebView) {
        self.webView = webView
        self.dock = dock
        self.visible = visible
        let scrollView = webView.scrollView
        if observation == nil {
            // u maskota (dole uprostřed) sklo schovat, ať ho tlačítka při scrollu nepřekrývají
            observation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.applyVisibility() }
            }
        }
        let ids = Set(newItems.map(\.id))
        for (id, _) in hosts where !ids.contains(id) {
            boxes[id]?.removeFromSuperview()
            boxes[id] = nil
            hosts[id] = nil
            items[id] = nil
        }
        for item in newItems {
            let tap: () -> Void = { [weak self] in self?.onTap(item.id) }
            if let host = hosts[item.id] {
                if items[item.id] != item { host.rootView = GlassItemView(item: item, tap: tap) }
            } else {
                let host = UIHostingController(rootView: GlassItemView(item: item, tap: tap))
                host.safeAreaRegions = []
                host.view.backgroundColor = UIColor.clear
                let box = GlassContainer()
                box.backgroundColor = UIColor.clear
                host.view.frame = box.bounds
                host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                box.addSubview(host.view)
                scrollView.addSubview(box)
                hosts[item.id] = host
                boxes[item.id] = box
            }
            hosts[item.id]?.overrideUserInterfaceStyle = dark ? .dark : .light
            boxes[item.id]?.frame = item.frame
            items[item.id] = item
        }
        applyVisibility()
    }

    private func applyVisibility() {
        guard let webView else { return }
        for (id, box) in boxes {
            var show = visible
            // u maskota (dole uprostřed) sklo schovat, ať ho tlačítka při scrollu nepřekrývají
            if show, let dock, let item = items[id] {
                let onScreen = webView.scrollView.convert(item.frame, to: webView)
                if onScreen.insetBy(dx: -6, dy: -6).intersects(dock) { show = false }
            }
            let alpha: CGFloat = show ? 1 : 0
            if box.alpha != alpha {
                UIView.animate(withDuration: 0.18) { box.alpha = alpha }
            }
            box.isUserInteractionEnabled = show
        }
    }
}

// MARK: - Řádky jídel (gramy / ml / kusy / porce)

struct LineSpec: Identifiable {
    let key: String
    let name: String
    let unit: String
    let amount: Double
    let min: Double
    let max: Double
    let step: Double
    let presets: [Double]
    let proteinPerUnit: Double
    let kcalPerUnit: Double
    var id: String { key }

    init?(_ raw: Any) {
        guard let d = raw as? [String: Any], let key = d["key"] as? String else { return nil }
        self.key = key
        name = d["name"] as? String ?? "Jídlo"
        unit = d["unit"] as? String ?? "g"
        amount = P.num(d, "amount") ?? 100
        min = P.num(d, "min") ?? 5
        max = Swift.max(P.num(d, "max") ?? 2000, amount)
        step = P.num(d, "step") ?? 5
        presets = P.nums(d, "presets")
        proteinPerUnit = P.num(d, "proteinPerUnit") ?? 0
        kcalPerUnit = P.num(d, "kcalPerUnit") ?? 0
    }

    func label(_ value: Double) -> String {
        let fraction = step < 1 ? 1 : 0
        switch unit {
        case "ks": return "\(cz(value, fraction)) ks"
        case "×": return "\(cz(value, fraction))×"
        default: return "\(cz(value, 0)) \(unit)"
        }
    }

    func summary(_ value: Double) -> String {
        "\(label(value)) · \(cz(value * proteinPerUnit, 1)) g bílkovin · \(cz(value * kcalPerUnit, 0)) kcal"
    }
}

/// Skleněná karta (Liquid Glass clear) – na iOS 26, jinak systémový materiál.
struct GlassCard: ViewModifier {
    var radius: CGFloat = 22

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // uvnitř skleněného panelu sklo nemá co lámat (sklo nevzorkuje sklo) → jemná systémová výplň a okraj
            content
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
        } else {
            content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
    }
}

struct AmountRow: View {
    let spec: LineSpec
    @Binding var amount: Double

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(spec.name).font(.body.weight(.semibold)).lineLimit(2)
                Text(spec.summary(amount))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: amount))
                    .animation(.snappy(duration: 0.2), value: amount)
            }
            Spacer(minLength: 8)
            Stepper("Množství", value: $amount, in: spec.min...spec.max, step: spec.step).labelsHidden()
        }
        .padding(14)
        .modifier(GlassCard())
        .sensoryFeedback(.selection, trigger: amount)
    }
}

/// Celkový součet řádků.
struct TotalRow: View {
    let lines: [LineSpec]
    let amounts: [String: Double]

    var body: some View {
        let protein = lines.reduce(0) { $0 + (amounts[$1.key] ?? $1.amount) * $1.proteinPerUnit }
        let kcal = lines.reduce(0) { $0 + (amounts[$1.key] ?? $1.amount) * $1.kcalPerUnit }
        HStack {
            Text("Celkem").font(.headline)
            Spacer()
            Text("\(cz(protein, 1)) g bílkovin · \(cz(kcal, 0)) kcal")
                .font(.headline).monospacedDigit()
                .contentTransition(.numericText(value: kcal))
                .animation(.snappy(duration: 0.2), value: kcal)
        }
        .padding(.horizontal, 4)
    }
}

/// Výběr množství pro jedno uložené jídlo (uvnitř okna Zapsat jídlo).
struct SavedAmountView: View {
    let spec: LineSpec
    let finish: ([String: Any]?) -> Void
    @State private var amount: Double

    init(spec: LineSpec, finish: @escaping ([String: Any]?) -> Void) {
        self.spec = spec
        self.finish = finish
        _amount = State(initialValue: spec.amount)
    }

    var body: some View {
        VStack(spacing: 16) {
            HeroNumber(value: amount, text: spec.label(amount), caption: "\(cz(amount * spec.proteinPerUnit, 1)) g bílkovin · \(cz(amount * spec.kcalPerUnit, 0)) kcal")
            HStack(spacing: 12) {
                Slider(value: snapped($amount, step: spec.step), in: spec.min...Swift.min(spec.max, Swift.max(600, amount)))
                    .sensoryFeedback(.selection, trigger: amount)
                Stepper("Množství", value: $amount, in: spec.min...spec.max, step: spec.step).labelsHidden()
            }
            if !spec.presets.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassGroup(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(spec.presets, id: \.self) { preset in
                                PresetButton(title: spec.label(preset), selected: amount == preset) {
                                    withAnimation(.snappy) { amount = preset }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .scrollClipDisabled()
            }
            Button {
                finish(["action": "saved", "key": spec.key, "amount": amount])
            } label: {
                Text("Zapsat \(spec.label(amount))").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .glassButton(prominent: true)
            .controlSize(.large)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .navigationTitle(spec.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Fotoaparát

struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onImage: onImage) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onImage: (UIImage?) -> Void
        init(onImage: @escaping (UIImage?) -> Void) { self.onImage = onImage }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onImage(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onImage(nil) }
    }
}

// MARK: - Skener čárových kódů (VisionKit: živý obraz, nic se nefotí)

enum BarcodeScanner {
    /// Zařízení umí živé skenování (A12+) a appka smí na kameru.
    @MainActor static var available: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }
}

struct BarcodeScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: true,
            isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        private var done = false
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case .barcode(let code) = item, let value = code.payloadStringValue, value.count >= 8 {
                    done = true
                    dataScanner.stopScanning()
                    onCode(value)
                    return
                }
            }
        }
    }
}

/// Celá obrazovka skeneru: živý obraz, nápověda a cesta ven na foto etikety.
struct ScannerScreen: View {
    let onCode: (String) -> Void
    let onLabelPhoto: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack {
            BarcodeScannerView(onCode: onCode).ignoresSafeArea()
            VStack {
                HStack {
                    Spacer()
                    Button("Zavřít", systemImage: "xmark") { onClose() }
                        .labelStyle(.iconOnly).font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .glassButton()
                }
                .padding(.horizontal, 20)
                Spacer()
                Text("Namiř na čárový kód na obalu")
                    .font(.headline).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 6)
                Button {
                    onLabelPhoto()
                } label: {
                    Label("Kód nejde? Vyfotit etiketu", systemImage: "text.viewfinder").font(.headline)
                        .padding(.vertical, 6).padding(.horizontal, 8)
                }
                .glassButton()
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .padding(.top, 8)
        }
        .background(Color.black)
    }
}

/// Fotka pro AI: max 1600 px, JPEG 0,8, base64 (web ji pošle na /api/analyze stejně jako fotku z prohlížeče).
func photoBase64(_ image: UIImage) -> String? {
    let longest = Swift.max(image.size.width, image.size.height)
    let scale = longest > 1600 ? 1600 / longest : 1
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let resized = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    return resized.jpegData(compressionQuality: 0.8)?.base64EncodedString()
}

// MARK: - Zapsat jídlo

struct ComposePanel: View {
    enum Stage { case input, loading, result, error, manual }
    enum Capture: String, Identifiable { case food, label, scanner; var id: String { rawValue } }

    let saved: [LineSpec]
    let analyze: ([String: Any]) async -> [String: Any]
    let finish: ([String: Any]?) -> Void

    @State private var tab = 0
    @State private var text = ""
    @State private var stage: Stage
    @State private var lines: [LineSpec]
    @State private var amounts: [String: Double] = [:]
    @State private var comment = ""
    @State private var errorText = ""
    @State private var offline = false
    @State private var lastRequest: [String: Any] = [:]
    @State private var capture: Capture?
    @State private var notFound = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var manualName = ""
    @State private var manualGrams = ""
    @State private var manualProtein = ""
    @State private var manualKcal = ""
    @FocusState private var textFocused: Bool

    let start: String?

    init(start: String? = nil, saved: [LineSpec], preview: [LineSpec], analyze: @escaping ([String: Any]) async -> [String: Any], finish: @escaping ([String: Any]?) -> Void) {
        self.start = start
        self.saved = saved
        self.analyze = analyze
        self.finish = finish
        _lines = State(initialValue: preview)
        _stage = State(initialValue: preview.isEmpty ? .input : .result)
        _comment = State(initialValue: preview.isEmpty ? "" : "Ukázka výsledku analýzy.")
    }

    /// Otevře foťák nebo skener. Přes nil, aby šel otevřít i po přerušeném pokusu (dřív se tlačítko „zaseklo“).
    private func open(_ target: Capture) {
        let resolved: Capture = target == .scanner && !BarcodeScanner.available ? .label : target
        capture = nil
        DispatchQueue.main.async { capture = resolved }
    }

    private func run(_ request: [String: Any]) {
        lastRequest = request
        notFound = false
        textFocused = false
        withAnimation(.snappy) { stage = .loading }
        Task { @MainActor in
            let result = await analyze(request)
            if (result["ok"] as? Bool) == true {
                let parsed = ((result["lines"] as? [Any]) ?? []).compactMap(LineSpec.init)
                lines = parsed
                amounts = Dictionary(uniqueKeysWithValues: parsed.map { ($0.key, $0.amount) })
                comment = result["comment"] as? String ?? ""
                Haptics.play(parsed.isEmpty ? "error" : "success")
                withAnimation(.snappy) { stage = parsed.isEmpty ? .error : .result }
                if parsed.isEmpty { errorText = "Nic jsem nerozpoznal. Zkus to popsat jinak." }
            } else {
                errorText = result["error"] as? String ?? "Analýza se nepovedla."
                offline = (result["offline"] as? Bool) ?? false
                notFound = (result["notFound"] as? Bool) ?? false
                Haptics.play("error")
                withAnimation(.snappy) { stage = .error }
            }
        }
    }

    private func sendPhoto(_ image: UIImage?, mode: String) {
        guard let image, let base64 = photoBase64(image) else { return }
        run(["kind": "photo", "base64": base64, "mode": mode])
    }

    var body: some View {
        NavigationStack {
            Group {
                switch stage {
                case .input: input
                case .loading: loading
                case .result: result
                case .error: failure
                case .manual: manual
                }
            }
            .navigationTitle("Zapsat jídlo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if stage == .result || stage == .manual || stage == .error {
                        Button("Zpět", systemImage: "chevron.backward") { withAnimation(.snappy) { stage = .input } }
                    } else {
                        Button("Zavřít", systemImage: "xmark") { finish(nil) }
                    }
                }
            }
            .fullScreenCover(item: $capture) { target in
                switch target {
                case .scanner:
                    ScannerScreen(
                        onCode: { code in
                            capture = nil
                            Haptics.play("success")
                            run(["kind": "barcode", "code": code])
                        },
                        onLabelPhoto: { open(.label) },
                        onClose: { capture = nil })
                case .food, .label:
                    CameraPicker { image in
                        capture = nil
                        sendPhoto(image, mode: target.rawValue)
                    }
                    .ignoresSafeArea()
                }
            }
            .task {
                // z widgetu nebo připomínky: rovnou text, foťák na jídlo, nebo skener etikety
                guard stage == .input, let start else { return }
                switch start {
                case "demo-foto": tab = 1; return
                case "demo-missing":
                    lastRequest = ["kind": "barcode", "code": "8590000000000"]
                    errorText = "Tenhle kód databáze nezná."; notFound = true; stage = .error; return
                default: break
                }
                // počkat, až panel dojede, jinak iOS foťák neotevře
                try? await Task.sleep(for: .milliseconds(700))
                switch start {
                case "photo": open(.food)
                case "label": tab = 1; open(.scanner)
                default: tab = 0; textFocused = true
                }
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task { @MainActor in
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        sendPhoto(image, mode: "food")
                    }
                    pickerItem = nil
                }
            }
        }
    }

    private var input: some View {
        ScrollView {
            VStack(spacing: 18) {
                Picker("Způsob zápisu", selection: $tab) {
                    Text("Text").tag(0)
                    Text("Foto").tag(1)
                    Text("Uložená").tag(2)
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: tab)

                switch tab {
                case 0:
                    TextField("Co jsi prasil?", text: $text, axis: .vertical)
                        .lineLimit(4...8)
                        .focused($textFocused)
                        .padding(16)
                        .modifier(GlassCard())
                    Button {
                        run(["kind": "text", "text": text.trimmingCharacters(in: .whitespacesAndNewlines)])
                    } label: {
                        Text("Spočítat").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .glassButton(prominent: true)
                    .controlSize(.large)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Zapsat ručně") { withAnimation(.snappy) { stage = .manual } }
                        .glassButton()
                case 1:
                    GlassGroup(spacing: 12) {
                        VStack(spacing: 12) {
                            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                Button { open(.scanner) } label: {
                                    Label("Naskenovat čárový kód", systemImage: "barcode.viewfinder").font(.headline)
                                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                                }
                                .glassButton(prominent: true)
                                photoButton("Vyfotit jídlo", "camera.fill") { open(.food) }
                                photoButton("Vyfotit etiketu", "text.viewfinder") { open(.label) }
                            }
                            PhotosPicker(selection: $pickerItem, matching: .images) {
                                Label("Vybrat z fotek", systemImage: "photo.on.rectangle").font(.headline)
                                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                            }
                            .glassButton()
                        }
                    }
                    Text("Kód najde hodnoty výrobce v databázi hned. Když ho nezná, vyfoť etiketu a AI přečte hodnoty na 100 g. Talíř AI rozloží na položky.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                default:
                    if saved.isEmpty {
                        Text("Zatím nemáš uložená jídla. Ulož si je z detailu jídla.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 20)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(saved) { spec in
                                NavigationLink {
                                    SavedAmountView(spec: spec, finish: finish)
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(spec.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                            Text(spec.summary(spec.amount)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
                                    }
                                    .padding(14)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .simultaneousGesture(TapGesture().onEnded { Haptics.play("light") })
                                .modifier(GlassCard())
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
    }

    private func photoButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
        }
        .glassButton()
    }

    private var loading: some View {
        VStack(spacing: 14) {
            Spacer()
            ProgressView().controlSize(.large)
            Text((lastRequest["kind"] as? String) == "barcode" ? "Hledám produkt…" : "Počítám…").font(.headline).foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var failure: some View {
        if notFound { return AnyView(missing) }
        return AnyView(VStack(spacing: 16) {
            Spacer()
            Image(systemName: offline ? "wifi.slash" : "exclamationmark.triangle").font(.system(size: 34)).foregroundStyle(.secondary)
            Text(offline ? "Jsi offline. AI potřebuje internet." : errorText)
                .font(.body).multilineTextAlignment(.center).padding(.horizontal, 24)
            GlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button("Zkusit znovu") { run(lastRequest) }.glassButton(prominent: true).disabled(lastRequest.isEmpty)
                    Button("Zapsat ručně") { withAnimation(.snappy) { stage = .manual } }.glassButton()
                }
            }
            Spacer()
        })
    }

    /// Kód není v databázi: rovnou nabídnout foto etikety nebo talíře.
    private var missing: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "barcode").font(.system(size: 34)).foregroundStyle(.secondary)
            Text(errorText).font(.headline).multilineTextAlignment(.center)
            Text("Vyfoť etiketu s výživovými údaji a AI je přečte. Nebo vyfoť rovnou talíř.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 24)
            GlassGroup(spacing: 10) {
                VStack(spacing: 10) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { open(.label) } label: {
                            Label("Vyfotit etiketu", systemImage: "text.viewfinder").font(.headline)
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                        }
                        .glassButton(prominent: true)
                        photoButton("Vyfotit jídlo", "camera.fill") { open(.food) }
                    }
                    Button("Zapsat ručně") { withAnimation(.snappy) { stage = .manual } }.glassButton()
                }
            }
            .padding(.horizontal, 20)
            Spacer()
        }
    }

    private var result: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(lines) { spec in
                    AmountRow(spec: spec, amount: Binding(get: { amounts[spec.key] ?? spec.amount }, set: { amounts[spec.key] = $0 }))
                }
                TotalRow(lines: lines, amounts: amounts).padding(.top, 4)
                if !comment.isEmpty {
                    Text(comment).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
                }
                Button {
                    var out: [String: Double] = [:]
                    for spec in lines { out[spec.key] = amounts[spec.key] ?? spec.amount }
                    finish(["action": "drafts", "amounts": out, "comment": comment])
                } label: {
                    Text("Uložit jídlo").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .glassButton(prominent: true)
                .controlSize(.large)
                .padding(.top, 6)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
    }

    private var manual: some View {
        Form {
            Section {
                TextField("Název (nepovinné)", text: $manualName)
                LabeledContent("Množství") {
                    HStack { TextField("–", text: $manualGrams).keyboardType(.decimalPad).multilineTextAlignment(.trailing); Text("g").foregroundStyle(.secondary) }
                }
                LabeledContent("Bílkoviny") {
                    HStack { TextField("0", text: $manualProtein).keyboardType(.decimalPad).multilineTextAlignment(.trailing); Text("g").foregroundStyle(.secondary) }
                }
                LabeledContent("Energie") {
                    HStack { TextField("0", text: $manualKcal).keyboardType(.numberPad).multilineTextAlignment(.trailing); Text("kcal").foregroundStyle(.secondary) }
                }
            } footer: {
                Text("Stačí bílkoviny a kalorie, třeba z etikety.")
            }
            Section {
                Button("Uložit jídlo") {
                    let num = { (s: String) in Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
                    finish(["action": "manual", "name": manualName, "grams": num(manualGrams), "proteinValue": num(manualProtein), "kcalValue": num(manualKcal)])
                }
                .glassButton(prominent: true)
                .frame(maxWidth: .infinity)
                .disabled(manualProtein.isEmpty && manualKcal.isEmpty)
            }
            .listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
    }
}

// MARK: - Detail jídla

struct MealPanel: View {
    let title: String
    let subtitle: String
    let comment: String
    let isToday: Bool
    let lines: [LineSpec]
    let finish: ([String: Any]?) -> Void

    @State private var amounts: [String: Double]
    @State private var askName = false
    @State private var foodName = ""
    @State private var confirmDelete = false

    init(title: String, subtitle: String, comment: String, isToday: Bool, lines: [LineSpec], finish: @escaping ([String: Any]?) -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.comment = comment
        self.isToday = isToday
        self.lines = lines
        self.finish = finish
        _amounts = State(initialValue: Dictionary(uniqueKeysWithValues: lines.map { ($0.key, $0.amount) }))
        _foodName = State(initialValue: title)
    }

    private var dirty: Bool { lines.contains { (amounts[$0.key] ?? $0.amount) != $0.amount } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(subtitle.prefix(1).uppercased() + subtitle.dropFirst()).font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 4)
                    ForEach(lines) { spec in
                        AmountRow(spec: spec, amount: Binding(get: { amounts[spec.key] ?? spec.amount }, set: { amounts[spec.key] = $0 }))
                    }
                    TotalRow(lines: lines, amounts: amounts).padding(.top, 4)
                    if !comment.isEmpty {
                        Text(comment).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
                    }
                    GlassGroup(spacing: 10) {
                        VStack(spacing: 10) {
                            if dirty {
                                wide("Uložit změny", "checkmark", prominent: true) { finish(["action": "save", "amounts": amounts]) }
                            }
                            if !isToday {
                                wide("Zapsat i dnes", "arrow.uturn.forward") { finish(["action": "copy"]) }
                            }
                            wide("Uložit jako moje jídlo", "bookmark") { askName = true }
                            Button(role: .destructive) { confirmDelete = true } label: {
                                Label("Smazat jídlo", systemImage: "trash").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                            }
                            .glassButton()
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zavřít", systemImage: "xmark") { finish(nil) }
                }
            }
            .alert("Uložit jako moje jídlo", isPresented: $askName) {
                TextField("Název", text: $foodName)
                Button("Uložit") { finish(["action": "saveFood", "name": foodName, "amounts": amounts]) }
                Button("Zrušit", role: .cancel) {}
            } message: {
                Text("Objeví se v Uložená a v Rychle zapsat.")
            }
            .confirmationDialog("Smazat tohle jídlo?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Smazat", role: .destructive) { finish(["action": "delete"]) }
            }
        }
    }

    private func wide(_ title: String, _ icon: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
        }
        .glassButton(prominent: prominent)
    }
}

/// Slider bez kroku (iOS 26 jinak kreslí pod něj tečky) – hodnota se zaokrouhluje na krok tady.
func snapped(_ value: Binding<Double>, step: Double) -> Binding<Double> {
    Binding(get: { value.wrappedValue }, set: { value.wrappedValue = (($0 / step).rounded() * step) })
}

// MARK: - Nové jídlo (Moje jídla)

struct NewFoodPanel: View {
    let finish: ([String: Any]?) -> Void

    @State private var name = ""
    @State private var perServing = false
    @State private var servingGrams = ""
    @State private var protein = ""
    @State private var kcal = ""
    @State private var carbs = ""
    @State private var fat = ""
    @FocusState private var focus: Field?

    enum Field { case name, serving, protein, kcal, carbs, fat }

    private func value(_ text: String) -> Double { Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var canSave: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Název jídla", text: $name)
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = perServing ? .serving : .protein }
                }
                Section {
                    Picker("Hodnoty platí", selection: $perServing) {
                        Text("Na 100 g").tag(false)
                        Text("Na porci").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .sensoryFeedback(.selection, trigger: perServing)
                }
                Section {
                    if perServing { field("Porce váží", "g", $servingGrams, .serving) }
                    field("Bílkoviny", "g", $protein, .protein)
                    field("Kalorie", "kcal", $kcal, .kcal)
                    field("Sacharidy", "g", $carbs, .carbs)
                    field("Tuky", "g", $fat, .fat)
                } footer: {
                    Text(perServing ? "Hodnoty pro jednu porci." : "Hodnoty na 100 g, jak bývají na etiketě.")
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Nové jídlo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zrušit", systemImage: "xmark") { finish(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Uložit", systemImage: "checkmark") {
                        Haptics.play("success")
                        finish(["name": name.trimmingCharacters(in: .whitespaces), "unit": perServing ? "serving" : "grams",
                                "servingGrams": value(servingGrams), "protein": value(protein), "kcal": value(kcal),
                                "carbs": value(carbs), "fat": value(fat)])
                    }
                    .glassButton(prominent: true)
                    .disabled(!canSave)
                }
            }
            .animation(.snappy, value: perServing)
            .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focus = .name } }
        }
    }

    private func field(_ label: String, _ unit: String, _ text: Binding<String>, _ id: Field) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 110)
                .focused($focus, equals: id)
            Text(unit).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onTapGesture { focus = id }
    }
}

// MARK: - Widgety, rychlý zápis a připomínky

/// Rychlý zápis z widgetu (eternity://log/text|photo|label) nebo z připomínky.
/// Odkaz může přijít dřív, než naběhne web, proto se drží, dokud si ho plugin nevyzvedne.
enum QuickLog {
    static let notification = Notification.Name("EternityQuickLog")
    private static var pending: String?

    static func route(_ mode: String) {
        pending = ["text", "photo", "label"].contains(mode) ? mode : "text"
        NotificationCenter.default.post(name: notification, object: nil)
    }

    static func take() -> String? {
        defer { pending = nil }
        return pending
    }

    static func handle(url: URL) -> Bool {
        guard url.scheme == "eternity" else { return false }
        // eternity://open (kroužek Dnešek) jen otevře appku, zápis jen eternity://log/…
        guard url.host == "log" else { return true }
        route(url.pathComponents.dropFirst().first ?? "text")
        return true
    }
}

struct TodaySnapshot: Codable {
    var date: String
    var kcal: Double
    var kcalGoal: Double
    var protein: Double
    var proteinGoal: Double
    var updated: Double
}

/// Sdílený kontejner appky a widgetu. Sideloadly skupinu přejmenuje na group.app.eternity.kcal.<TÝM>,
/// proto se skutečné jméno čte z vlastního podpisového profilu (appka i widget každý ze svého).
enum SharedStore {
    static let base = "group.app.eternity.kcal"
    static let key = "today"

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

    /// Pro diagnostiku: skupina a jestli k ní iOS dal kontejner.
    static var status: String {
        let name = suite
        let ok = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) != nil
        return "\(name) · \(ok ? "kontejner OK" : "bez kontejneru")"
    }

    /// Vrací, jestli se zápis do sdíleného kontejneru povedl (bez App Group widget data neuvidí).
    @discardableResult
    static func save(_ snapshot: TodaySnapshot) -> Bool {
        let name = suite
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) != nil,
              let defaults = UserDefaults(suiteName: name),
              let data = try? JSONEncoder().encode(snapshot) else { return false }
        defaults.set(data, forKey: key)
        return true
    }
}

/// Připomínky „zapiš jídlo“ na pár dní dopředu. Termín se přeskočí, když jídlo přibylo krátce před ním.
enum Reminders {
    private static let slots: [(hour: Int, minute: Int, title: String, body: String)] = [
        (9, 30, "Snídaně?", "Co sis dal ráno? Zapiš to, dokud si to pamatuješ."),
        (13, 0, "Oběd zapsaný?", "Vyfoť talíř nebo napiš, co bylo. Zabere to pár vteřin."),
        (16, 30, "Svačina", "Něco malého mezi tím? I to se počítá."),
        (20, 0, "Večeře", "Zapiš večeři, ať den sedí, než půjdeš spát.")
    ]
    private static let prefix = "eternity.reminder."

    static func reschedule(lastMeal: Date?, enabled: Bool) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted { schedule(center, lastMeal: lastMeal, enabled: enabled) }
                }
            case .denied:
                return
            default:
                schedule(center, lastMeal: lastMeal, enabled: enabled)
            }
        }
    }

    private static func schedule(_ center: UNUserNotificationCenter, lastMeal: Date?, enabled: Bool) {
        center.getPendingNotificationRequests { pending in
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
            guard enabled else { return }
            let calendar = Calendar.current
            let now = Date()
            for day in 0..<5 {
                guard let date = calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now)) else { continue }
                for slot in slots {
                    guard let fire = calendar.date(bySettingHour: slot.hour, minute: slot.minute, second: 0, of: date), fire > now else { continue }
                    // jídlo zapsané v posledních 2,5 h před termínem → připomínka není potřeba
                    if let lastMeal, lastMeal <= fire, fire.timeIntervalSince(lastMeal) < 2.5 * 3600 { continue }
                    let content = UNMutableNotificationContent()
                    content.title = slot.title
                    content.body = slot.body
                    content.sound = .default
                    content.userInfo = ["quickLog": "text"]
                    let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                    let id = prefix + "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)-\(slot.hour)"
                    center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
                }
            }
        }
    }
}

/// Klepnutí na připomínku otevře rovnou zápis jídla.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let mode = response.notification.request.content.userInfo["quickLog"] as? String ?? "text"
        DispatchQueue.main.async { QuickLog.route(mode) }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // v otevřené appce připomínku neukazovat
        completionHandler([])
    }
}
