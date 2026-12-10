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
        // web pozná, že maskota (i spouštěcí obrazovku) kreslí appka: nezobrazí svůj statický splash ani úvod
        webView?.configuration.userContentController.addUserScript(
            WKUserScript(source: "window.__nativeMascot = true; window.__nativeLists = true;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }

    private var booted = false

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // maskot naskočí hned po spuštění a překryje načítání webu
        guard !booted, view.bounds.width > 0, view.window != nil else { return }
        booted = true
        native.mascotDock(in: view)?.startBoot()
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
        CAPPluginMethod(name: "syncToday", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setMascot", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setLists", returnType: CAPPluginReturnPromise)
    ]

    lazy var listLayer = ListLayer { [weak self] list, id, action in
        self?.notifyListeners("listAction", data: ["list": list, "id": id, "action": action])
    }

    /// Web posílá seznamy Dnes a Rychle zapsat: místo v dokumentu (x, y, w, h) a řádky.
    @objc func setLists(_ call: CAPPluginCall) {
        let params = Self.params(of: call)
        let visible = (params["visible"] as? Bool) ?? true
        let lists: [NativeListSpec] = ((params["lists"] as? [Any]) ?? []).compactMap { raw in
            guard let d = raw as? [String: Any], let id = d["id"] as? String else { return nil }
            let rows: [NativeRow] = ((d["rows"] as? [Any]) ?? []).compactMap { r in
                guard let r = r as? [String: Any], let rid = r["id"] as? String else { return nil }
                return NativeRow(id: rid, title: r["title"] as? String ?? "", subtitle: r["subtitle"] as? String ?? "",
                                 badge: r["badge"] as? String ?? "–", trailing: r["trailing"] as? String)
            }
            let frame = CGRect(x: P.num(d, "x") ?? 0, y: P.num(d, "y") ?? 0, width: P.num(d, "w") ?? 0, height: P.num(d, "h") ?? 0)
            return NativeListSpec(id: id, frame: frame, rows: rows)
        }
        DispatchQueue.main.async {
            guard let webView = self.bridge?.webView else { return call.resolve() }
            self.listLayer.update(lists: lists, visible: visible, in: webView)
            call.resolve()
        }
    }

    /// nativní maskot v docku (vznikne hned po spuštění, nebo při prvním setMascot z webu)
    var mascot: MascotDock?

    func mascotDock(in view: UIView) -> MascotDock? {
        if let mascot { return mascot }
        let dock = MascotDock(in: view, webView: bridge?.webView)
        dock.onTap = { [weak self] in self?.notifyListeners("mascotTap", data: [:]) }
        dock.onIntroDone = { [weak self] in self?.notifyListeners("mascotIntroDone", data: [:]) }
        mascot = dock
        return dock
    }

    /// Web posílá stav maskota: nálada, schovaný pod stránkou, úvod, kam koukat (souřadnice dokumentu), počet jídel.
    @objc func setMascot(_ call: CAPPluginCall) {
        let params = Self.params(of: call)
        DispatchQueue.main.async {
            guard let vc = self.bridge?.viewController else { return call.resolve() }
            _ = self.mascotDock(in: vc.view)
            var eye: CGRect?
            if let e = params["eye"] as? [String: Any] {
                eye = CGRect(x: P.num(e, "x") ?? 0, y: P.num(e, "y") ?? 0, width: P.num(e, "w") ?? 0, height: P.num(e, "h") ?? 0)
            }
            self.mascot?.update(
                mood: MascotMood(rawValue: params["mood"] as? String ?? "") ?? .calm,
                hidden: (params["hidden"] as? Bool) ?? false,
                intro: (params["intro"] as? Bool) ?? false,
                eye: eye,
                feed: Int(P.num(params, "feed") ?? 0))
            call.resolve()
        }
    }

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

        // okno Zapsat jídlo otevřené klepnutím na maskota z něj vyroste (a při zavření se do něj vlije)
        var source: MascotSource?
        if kind == "compose", let dock = mascot, dock.consumeMorphTap() {
            source = MascotSource(model: dock.model, center: dock.windowCenter())
            dock.beginMorph()
        }
        let morphed = source != nil
        let box = SheetResult { [weak self] result in
            if morphed { self?.mascot?.endMorph() }
            completion(result)
        }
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
        let overlay = UIHostingController(rootView: SheetPresenter(model: box.model, content: AnyView(sheetContent), mascot: source) { [weak box] in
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
struct MascotSource {
    let model: MascotModel
    let center: CGPoint
}

struct SheetPresenter: View {
    @ObservedObject var model: SheetModel
    let content: AnyView
    var mascot: MascotSource? = nil
    let onDismiss: () -> Void
    @Namespace private var morph

    var body: some View {
        ZStack {
            Color.clear
            if let mascot {
                MascotMorphSource(model: mascot.model, center: mascot.center, namespace: morph)
            }
        }
        .ignoresSafeArea()
        .sheet(isPresented: $model.shown, onDismiss: onDismiss) { sheetBody }
        .onAppear { model.shown = true }
    }

    @ViewBuilder private var sheetBody: some View {
        if mascot != nil, #available(iOS 18.0, *) {
            content.navigationTransition(.zoom(sourceID: "mascot", in: morph))
        } else {
            content
        }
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
    private weak var webView: WKWebView?
    private var link: CADisplayLink?
    private var scrollObservation: NSKeyValueObservation?
    private var lastScrollY: CGFloat = 0
    private var scrollLookUntil: CFTimeInterval = 0
    private var scrollLookDir: Double = 0

    var onTap: (() -> Void)?
    var onIntroDone: (() -> Void)?

    // stav z webu
    private var mood: MascotMood = .calm
    private var hidden = false
    private var eyeRect: CGRect?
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

    init(in parent: UIView, webView: WKWebView?) {
        host = UIHostingController(rootView: MascotDockView(model: model))
        super.init()
        self.parent = parent
        self.webView = webView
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

        if let scroll = webView?.scrollView {
            lastScrollY = scroll.contentOffset.y
            scrollObservation = scroll.observe(\.contentOffset, options: [.new]) { [weak self] scroll, _ in
                DispatchQueue.main.async { self?.scrolled(scroll.contentOffset.y) }
            }
        }
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    // MARK: Stav z webu

    func update(mood newMood: MascotMood, hidden newHidden: Bool, intro: Bool, eye: CGRect?, feed newFeed: Int) {
        let previous = mood
        mood = newMood
        eyeRect = eye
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
        cover.backgroundColor = UIColor(red: 0x13 / 255.0, green: 0x12 / 255.0, blue: 0x17 / 255.0, alpha: 1)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        parent.insertSubview(cover, belowSubview: container)
        self.cover = cover
        booting = true
        introSeen = true
        phase = .intro
        x = 0; y = parent.bounds.midY - homePoint().y; vx = 0; vy = 0
        scale = Self.introScale; vs = 0; introT = 0
        place()
        // pojistka: když web do 10 s neodpoví, kryt stejně zmizí
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.releaseBoot() }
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
        return CGPoint(x: parent.bounds.midX, y: parent.bounds.height - parent.safeAreaInsets.bottom - 13 - 44)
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

    private func scrolled(_ offset: CGFloat) {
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
        } else if let rect = eyeRect, let parent, let scroll = webView?.scrollView {
            let target = CGPoint(x: rect.midX - scroll.contentOffset.x, y: rect.midY - scroll.contentOffset.y)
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

// MARK: - Nativní seznamy Dnes a Rychle zapsat
// Web místo řádků nechá prázdné místo (výška = počet řádků × 66 bodů) a pošle data řádků.
// Tady se na to místo ve scrollu WKWebView posadí skutečný SwiftUI List: swipe akce, kontextové
// menu a haptika jako v Apple Music. Akce jdou zpátky na web, který dál ukládá.

struct NativeRow: Equatable, Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let badge: String
    let trailing: String?
}

struct NativeListSpec: Equatable {
    let id: String
    let frame: CGRect
    let rows: [NativeRow]
}

struct NativeListView: View {
    let spec: NativeListSpec
    let act: (String, String) -> Void
    static let rowHeight: CGFloat = 66

    private var isToday: Bool { spec.id == "today" }
    private let magenta = Color(hex: 0xda3dc0)
    private let blue = Color(hex: 0x335fcf)

    var body: some View {
        List {
            ForEach(spec.rows) { row in
                rowView(row)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(Color.white.opacity(0.1))
                    .listRowSeparator(row.id == spec.rows.first?.id ? .hidden : .visible, edges: .top)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 58 }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) { trailingActions(row) }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) { leadingActions(row) }
                    .contextMenu { menu(row) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDisabled(true)
        .contentMargins(.vertical, 0, for: .scrollContent)
        .environment(\.defaultMinListRowHeight, Self.rowHeight)
        .environment(\.locale, Locale(identifier: "cs_CZ"))
    }

    private func send(_ row: NativeRow, _ action: String, haptic: String = "medium") {
        Haptics.play(haptic)
        act(row.id, action)
    }

    private func rowView(_ row: NativeRow) -> some View {
        HStack(spacing: 12) {
            // bílkoviny na místě obalu alba
            VStack(spacing: 0) {
                Text(row.badge).font(.system(size: 15, weight: .bold, design: .rounded)).monospacedDigit()
                    .minimumScaleFactor(0.7).lineLimit(1)
                Text("g").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            }
            .frame(width: 46, height: 46)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
            .accessibilityLabel("\(row.badge) gramů bílkovin")

            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Text(row.subtitle).font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 4)
            if let trailing = row.trailing {
                Text(trailing).font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit()
            }
            if !isToday {
                Button { send(row, "log") } label: {
                    Image(systemName: "plus").font(.system(size: 16, weight: .semibold)).frame(width: 36, height: 36)
                }
                .buttonStyle(.borderless)
                .modifier(CircleGlass())
                .accessibilityLabel("Zapsat \(row.title)")
            }
            Menu { menu(row) } label: {
                Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                    .frame(width: 34, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Další akce")
        }
        .padding(.leading, 0)
        .frame(height: Self.rowHeight)
        .contentShape(Rectangle())
        .onTapGesture { send(row, isToday ? "open" : "amount", haptic: "light") }
        .foregroundStyle(.white)
    }

    @ViewBuilder private func trailingActions(_ row: NativeRow) -> some View {
        if isToday {
            Button(role: .destructive) { send(row, "delete", haptic: "medium") } label: { Label("Smazat", systemImage: "trash") }
        } else {
            Button { send(row, "amount", haptic: "light") } label: { Label("Množství", systemImage: "slider.horizontal.3") }.tint(blue)
        }
    }

    @ViewBuilder private func leadingActions(_ row: NativeRow) -> some View {
        if isToday {
            Button { send(row, "repeat", haptic: "success") } label: { Label("Znovu", systemImage: "arrow.clockwise") }.tint(magenta)
            Button { send(row, "saveFood", haptic: "success") } label: { Label("Uložit", systemImage: "bookmark") }.tint(blue)
        } else {
            Button { send(row, "log", haptic: "success") } label: { Label("Zapsat", systemImage: "plus") }.tint(magenta)
        }
    }

    @ViewBuilder private func menu(_ row: NativeRow) -> some View {
        if isToday {
            Button { send(row, "open", haptic: "light") } label: { Label("Upravit", systemImage: "pencil") }
            Button { send(row, "repeat", haptic: "success") } label: { Label("Zapsat znovu", systemImage: "arrow.clockwise") }
            Button { send(row, "saveFood", haptic: "success") } label: { Label("Uložit do Mých jídel", systemImage: "bookmark") }
            Divider()
            Button(role: .destructive) { send(row, "delete") } label: { Label("Smazat", systemImage: "trash") }
        } else {
            Button { send(row, "log", haptic: "success") } label: { Label("Zapsat", systemImage: "plus") }
            Button { send(row, "amount", haptic: "light") } label: { Label("Změnit množství", systemImage: "slider.horizontal.3") }
        }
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

final class ListLayer {
    private var hosts: [String: UIHostingController<NativeListView>] = [:]
    private var specs: [String: NativeListSpec] = [:]
    private let onAction: (String, String, String) -> Void

    init(onAction: @escaping (String, String, String) -> Void) {
        self.onAction = onAction
    }

    func update(lists: [NativeListSpec], visible: Bool, in webView: WKWebView) {
        let scrollView = webView.scrollView
        let ids = Set(lists.map(\.id))
        for (id, host) in hosts where !ids.contains(id) {
            host.view.removeFromSuperview()
            hosts[id] = nil
            specs[id] = nil
        }
        for spec in lists {
            let act: (String, String) -> Void = { [weak self] row, action in self?.onAction(spec.id, row, action) }
            if let host = hosts[spec.id] {
                if specs[spec.id] != spec { host.rootView = NativeListView(spec: spec, act: act) }
            } else {
                let host = UIHostingController(rootView: NativeListView(spec: spec, act: act))
                host.safeAreaRegions = []
                host.view.backgroundColor = .clear
                host.overrideUserInterfaceStyle = .dark
                scrollView.addSubview(host.view)
                hosts[spec.id] = host
            }
            hosts[spec.id]?.view.frame = spec.frame
            specs[spec.id] = spec
        }
        for host in hosts.values {
            let alpha: CGFloat = visible ? 1 : 0
            if host.view.alpha != alpha { UIView.animate(withDuration: 0.18) { host.view.alpha = alpha } }
            host.view.isUserInteractionEnabled = visible
        }
    }
}
