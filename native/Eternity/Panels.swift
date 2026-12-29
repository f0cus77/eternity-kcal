import SwiftUI
import UIKit
import PhotosUI
import VisionKit

// Panely (sheets) převzaté z dosavadní appky beze změny vzhledu. Vracejí jen hodnoty, ukládá AppStore.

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
                .font(.custom("Outfit-Bold", size: 60, relativeTo: .largeTitle))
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
            if prominent { self.foregroundStyle(Color(uiColor: .systemBackground)).buttonStyle(.glassProminent) } else { self.buttonStyle(.bordered).buttonBorderShape(.capsule) }
        } else {
            if prominent { self.foregroundStyle(Color(uiColor: .systemBackground)).buttonStyle(.borderedProminent) } else { self.buttonStyle(.bordered) }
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

/// Text / Foto / Uložená: systémový přepínač se skleněným jezdcem, jen vysoký 56 bodů a s ikonou.
/// SwiftUI Picker výšku měnit neumí, UISegmentedControl ano.
struct ModeSwitch: UIViewRepresentable {
    @Binding var selection: Int
    private static let height: CGFloat = 56
    private static let items = [("Text", "pencil"), ("Foto", "camera.fill"), ("Uložená", "bookmark.fill")]

    /// Segment umí jen text, nebo jen obrázek, proto se ikona s popiskem kreslí do jednoho obrázku.
    private static func segment(_ title: String, _ icon: String) -> UIImage {
        let font = UIFont(name: "Outfit-Bold", size: 17) ?? .systemFont(ofSize: 17, weight: .bold)
        let text = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: UIColor.black])
        let symbol = UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)) ?? UIImage()
        let textSize = text.size(), gap: CGFloat = 7
        let size = CGSize(width: ceil(symbol.size.width + gap + textSize.width), height: ceil(max(symbol.size.height, textSize.height)))
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            symbol.withTintColor(.black, renderingMode: .alwaysOriginal)
                .draw(at: CGPoint(x: 0, y: (size.height - symbol.size.height) / 2))
            text.draw(at: CGPoint(x: symbol.size.width + gap, y: (size.height - textSize.height) / 2))
        }.withRenderingMode(.alwaysTemplate)
        image.accessibilityLabel = title
        return image
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl(items: Self.items.map { Self.segment($0.0, $0.1) })
        control.selectedSegmentIndex = selection
        control.accessibilityLabel = "Způsob zápisu"
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        context.coordinator.parent = self
        if control.selectedSegmentIndex != selection { control.selectedSegmentIndex = selection }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.intrinsicContentSize.width, height: Self.height)
    }

    final class Coordinator: NSObject {
        var parent: ModeSwitch
        init(_ parent: ModeSwitch) { self.parent = parent }
        @objc func changed(_ control: UISegmentedControl) {
            withAnimation(.snappy) { parent.selection = control.selectedSegmentIndex }
        }
    }
}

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

    private var blank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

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
                // z připomínky: rovnou psaní
                guard stage == .input, let start else { return }
                switch start {
                case "demo-foto", "photo": tab = 1; return
                case "saved": tab = 2; return
                case "scan", "camera":
                    tab = 1
                    try? await Task.sleep(for: .milliseconds(450))
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { open(start == "scan" ? .scanner : .food) }
                    return
                case "demo-loading": lastRequest = ["kind": "text"]; stage = .loading; return
                case "demo-error": lastRequest = ["kind": "text"]; offline = true; stage = .error; return
                case "demo-missing":
                    lastRequest = ["kind": "barcode", "code": "8590000000000"]
                    errorText = "Tenhle kód databáze nezná."; notFound = true; stage = .error; return
                default: break
                }
                // počkat, až panel dojede
                try? await Task.sleep(for: .milliseconds(700))
                tab = 0
                textFocused = true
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
                ModeSwitch(selection: $tab)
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
                        Text("Spočítat").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6).opacity(blank ? 0 : 1)
                    }
                    .glassButton(prominent: true)
                    .controlSize(.large)
                    .disabled(blank)
                    .overlay {
                        // sklo text neaktivního tlačítka zeslabí tak, že nejde přečíst, proto leží nad ním
                        if blank { Text("Spočítat").font(.headline).foregroundStyle(Color.muted).allowsHitTesting(false).accessibilityHidden(true) }
                    }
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
