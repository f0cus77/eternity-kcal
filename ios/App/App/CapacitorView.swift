import SwiftUI
import UIKit
import Capacitor
import WebKit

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
                    self.native.show(kind: kind, params: EternityNativePlugin.demoParams(kind), dark: true, from: self) { _ in }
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
        CAPPluginMethod(name: "setGlass", returnType: CAPPluginReturnPromise)
    ]

    private lazy var glassLayer = GlassLayer { [weak self] id in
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
        var detents: [UISheetPresentationController.Detent] = [.medium(), .large()]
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
            detents = [.custom(identifier: .init("goals")) { context in context.maximumDetentValue * 0.86 }, .large()]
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
        default:
            completion(["cancelled": true, "error": "Neznámý panel \(kind)"])
            return
        }

        let host = UIHostingController(rootView: root
            .tint(accent)
            .environment(\.locale, Locale(identifier: "cs_CZ"))
            .modifier(ClearSheetBackground()))
        host.overrideUserInterfaceStyle = dark ? .dark : .light
        if let sheet = host.sheetPresentationController {
            sheet.detents = detents
            sheet.prefersGrabberVisible = true
            sheet.delegate = box
        }
        box.host = host
        Haptics.play("light")
        top.present(host, animated: true)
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

    static func demoParams(_ kind: String) -> [String: Any] {
        switch kind {
        case "goals": return ["kcal": 2250, "protein": 140, "target": 78.0, "weeks": 12, "weight": 82.4, "strengthKcal": 380]
        case "weight": return ["value": 82.4]
        case "steps": return ["value": 8500, "weight": 82.4]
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
final class SheetResult: NSObject, UISheetPresentationControllerDelegate {
    private let completion: ([String: Any]) -> Void
    weak var host: UIViewController?
    private var done = false

    init(completion: @escaping ([String: Any]) -> Void) {
        self.completion = completion
    }

    func finish(_ result: [String: Any]?) {
        guard !done else { return }
        done = true
        if result != nil { Haptics.play("success") }
        host?.dismiss(animated: true)
        var out: [String: Any] = ["cancelled": result == nil]
        result?.forEach { out[$0.key] = $0.value }
        completion(out)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        guard !done else { return }
        done = true
        completion(["cancelled": true])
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
        if #available(iOS 26.0, *) {
            // neutrální tint (bílá / téměř černá) → text na výrazném skle v opačné barvě, jinak by splynul
            // běžná tlačítka: varianta .clear (průhlednější, víc láme okraje – jako nastavení „Clear“ v iOS)
            if prominent { self.buttonStyle(.glassProminent).foregroundStyle(Color(uiColor: .systemBackground)) } else { self.buttonStyle(.glass(.clear)) }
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
                    Slider(value: $kcal, in: 500...4000, step: 50) {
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
                Slider(value: $steps, in: 0...30000, step: 500) {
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
                    Slider(value: $amount, in: minValue...sliderMax, step: step)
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
                Rectangle().fill(.clear).glassEffect(.clear, in: .rect)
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

/// Spravuje skleněná tlačítka ve scrollView webu: scrollují s obsahem bez zpoždění, sklo láme skutečný obsah pod nimi.
final class GlassLayer: NSObject {
    private var hosts: [String: UIHostingController<GlassItemView>] = [:]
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
        for (id, host) in hosts where !ids.contains(id) {
            host.view.removeFromSuperview()
            hosts[id] = nil
            items[id] = nil
        }
        for item in newItems {
            let tap: () -> Void = { [weak self] in self?.onTap(item.id) }
            if let host = hosts[item.id] {
                if items[item.id] != item { host.rootView = GlassItemView(item: item, tap: tap) }
            } else {
                let host = UIHostingController(rootView: GlassItemView(item: item, tap: tap))
                host.view.backgroundColor = UIColor.clear
                scrollView.addSubview(host.view)
                hosts[item.id] = host
            }
            hosts[item.id]?.overrideUserInterfaceStyle = dark ? .dark : .light
            hosts[item.id]?.view.frame = item.frame
            items[item.id] = item
        }
        applyVisibility()
    }

    private func applyVisibility() {
        guard let webView else { return }
        for (id, host) in hosts {
            var show = visible
            if show, let dock, let item = items[id] {
                let onScreen = webView.scrollView.convert(item.frame, to: webView)
                if onScreen.insetBy(dx: -6, dy: -6).intersects(dock) { show = false }
            }
            let alpha: CGFloat = show ? 1 : 0
            if host.view.alpha != alpha {
                UIView.animate(withDuration: 0.18) { host.view.alpha = alpha }
            }
            host.view.isUserInteractionEnabled = show
        }
    }
}
