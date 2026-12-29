import SwiftUI
import UIKit
import Observation

enum AppTab: Hashable { case today, week, log, weight, foods }

struct Toast: Equatable {
    let id = UUID()
    let text: String
    var undo: (() -> Void)?
    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

/// Co je zrovna na obrazovce, a otevírání panelů.
@MainActor @Observable
final class AppUI {
    var tab = AppTab.today
    var day = Day.today
    /// dnešní datum; mění se o půlnoci a při návratu do appky
    private(set) var today = Day.today
    var toast: Toast?
    /// panel zakrývá obrazovku → animace na pozadí stojí
    var covered = false
    /// úvodní nekonečno už je na svém místě
    var ready = false
    /// jedno nekonečno pro úvod i hlavní obrazovku, ať mezi nimi nic neskočí
    @ObservationIgnored let infinity = InfinityEngine()
    @ObservationIgnored var infinityFrame = CGRect.zero

    @ObservationIgnored let store: AppStore
    @ObservationIgnored weak var root: RootController?
    @ObservationIgnored private var drafts: [Portion] = []

    init(store: AppStore) { self.store = store }

    func refreshDay() {
        let now = Day.today
        guard now != today else { return }
        if day == today { day = now }
        today = now
    }

    func say(_ text: String, undo: (() -> Void)? = nil) {
        withAnimation(.snappy(duration: 0.25)) { toast = Toast(text: text, undo: undo) }
    }

    func show(day key: String) {
        withAnimation(.snappy(duration: 0.25)) { day = key }
        tab = .today
    }

    // MARK: Jídlo

    func compose(_ start: String? = nil, morph: Bool = false, preview: [Portion] = []) {
        FoodAPI.warmUp()
        let saved = store.data.customFoods.map(Portion.init(food:))
        drafts = preview
        root?.panel(morph: morph, make: { finish in
            AnyView(ComposePanel(
                start: start,
                saved: saved.compactMap { LineSpec($0.spec($0.defaultAmount)) },
                preview: preview.compactMap { LineSpec($0.spec($0.defaultAmount)) },
                analyze: { [weak self] request in await self?.analyze(request) ?? ["ok": false] },
                finish: finish))
        }, done: { [weak self] out in self?.saveComposed(out, saved) })
    }

    private func analyze(_ request: [String: Any]) async -> [String: Any] {
        do {
            let found: ([Portion], String)
            switch request["kind"] as? String {
            case "barcode": found = try await FoodAPI.barcode(request["code"] as? String ?? "")
            case "photo": found = try await FoodAPI.photo(request["base64"] as? String ?? "", label: request["mode"] as? String == "label")
            default: found = try await FoodAPI.text(request["text"] as? String ?? "")
            }
            drafts = found.0
            return ["ok": true, "comment": found.1, "lines": found.0.map { $0.spec($0.defaultAmount) }]
        } catch let error as FoodError {
            return ["ok": false, "error": error.message, "offline": error.offline, "notFound": error.notFound]
        } catch { return ["ok": false, "error": "Analýza se nepovedla."] }
    }

    private func saveComposed(_ out: [String: Any], _ saved: [Portion]) {
        switch out["action"] as? String {
        case "drafts":
            let amounts = out["amounts"] as? [String: Double] ?? [:]
            let items = drafts.map { $0.item(amounts[$0.key] ?? $0.defaultAmount) }
            if !items.isEmpty { log(items, comment: out["comment"] as? String ?? "") }
        case "saved":
            guard let source = saved.first(where: { $0.key == out["key"] as? String }), let amount = out["amount"] as? Double else { return }
            log([source.item(amount)], comment: "Z uložených jídel")
        case "manual":
            let name = (out["name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            let grams = out["grams"] as? Double ?? 0
            let macros = Macros(kcal: out["kcalValue"] as? Double ?? 0, protein: out["proteinValue"] as? Double ?? 0).scaled(1)
            log([FoodItem(name: name.isEmpty ? "Jídlo" : name, grams: grams > 0 ? grams : nil, macros: macros)], comment: "Zapsáno ručně")
        default: break
        }
    }

    private func log(_ items: [FoodItem], comment: String) {
        let target = tab == .today ? day : today
        let meal = withAnimation(.snappy) { store.log(items, day: target, comment: comment) }
        logged(meal)
    }

    private func logged(_ meal: Meal) {
        let place = meal.date == today ? "Zapsáno" : "Zapsáno na \(Day.short(meal.date))"
        say("\(place): \(num(meal.total.kcal, 0)) kcal") { [weak self] in self?.store.remove(meal.id) }
    }

    func log(_ portion: Portion, _ amount: Double) {
        Haptics.play("success")
        log([portion.item(amount)], comment: "")
    }

    /// Výběr množství; „Zapsat“ rovnou uloží.
    func amount(_ portion: Portion) {
        let s = portion.spec(portion.defaultAmount)
        root?.panel(make: { finish in
            AnyView(GramsPanel(name: portion.name, unit: portion.unitText, value: portion.defaultAmount,
                               min: s["min"] as? Double ?? 5, max: s["max"] as? Double ?? 2000, step: s["step"] as? Double ?? 5,
                               presets: s["presets"] as? [Double] ?? [], proteinPerUnit: s["proteinPerUnit"] as? Double ?? 0,
                               kcalPerUnit: s["kcalPerUnit"] as? Double ?? 0, gramsPerUnit: s["gramsPerUnit"] as? Double,
                               actionLabel: "Zapsat", finish: finish))
        }, done: { [weak self] out in
            if let value = out["value"] as? Double { self?.log([portion.item(value)], comment: "") }
        })
    }

    func open(_ meal: Meal) {
        let lines = meal.items.map { ($0, Portion(item: $0)) }
        root?.panel(make: { finish in
            AnyView(MealPanel(title: meal.name, subtitle: Day.text(meal.time, "EEEE d. MMMM H:mm"), comment: meal.comment,
                              isToday: meal.date == Day.today,
                              lines: lines.compactMap { LineSpec($0.1.spec($0.1.defaultAmount, key: $0.0.id)) }, finish: finish))
        }, done: { [weak self] out in
            guard let self else { return }
            let amounts = out["amounts"] as? [String: Double] ?? [:]
            let items = lines.map { item, portion -> FoodItem in
                guard let value = amounts[item.id], value != portion.defaultAmount else { return item }
                return portion.item(value, id: item.id)
            }
            switch out["action"] as? String {
            case "save":
                var edited = meal
                edited.items = items
                edited.total = Macros.sum(items.map(\.macros))
                withAnimation(.snappy) { self.store.save(edited) }
                self.say("Uloženo") { [weak self] in self?.store.save(meal) }
            case "copy": self.again(meal)
            case "delete": self.delete(meal)
            case "saveFood":
                let name = (out["name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                self.keep(name: name.isEmpty ? meal.name : name, items: items)
            default: break
            }
        })
    }

    func again(_ meal: Meal) {
        let target = today
        let copy = withAnimation(.snappy) { store.copy(meal, to: target) }
        logged(copy)
    }

    func delete(_ meal: Meal) {
        withAnimation(.snappy) { store.remove(meal.id) }
        say("Smazáno: \(meal.name)") { [weak self] in self?.store.save(meal) }
    }

    func keep(name: String, items: [FoodItem]) {
        store.saveAsFood(name: name, total: Macros.sum(items.map(\.macros)), grams: items.reduce(0) { $0 + ($1.grams ?? 0) })
        say("Uloženo do Jídel")
    }

    // MARK: Ostatní panely

    func newFood() {
        root?.panel(detents: [.fraction(0.86), .large], make: { AnyView(NewFoodPanel(finish: $0)) }, done: { [weak self] out in
            guard let self, let name = out["name"] as? String, !name.isEmpty else { return }
            func value(_ key: String) -> Double { out[key] as? Double ?? 0 }
            let serving = out["unit"] as? String == "serving"
            let grams = value("servingGrams")
            withAnimation(.snappy) {
                self.store.add(CustomFood(id: UUID().uuidString, name: name,
                                          macrosPerServing: Macros(kcal: value("kcal"), protein: value("protein"), carbs: value("carbs"), fat: value("fat")),
                                          unit: serving ? "serving" : "grams", servingGrams: serving ? (grams > 0 ? grams : nil) : 100,
                                          maxServings: serving ? 4 : nil))
            }
        })
    }

    func goals() {
        let profile = store.data.profile, weight = store.weight
        let weeks = profile?.target_date.map { max(1, Int((Double(Day.diff(today, $0)) / 7).rounded())) } ?? 12
        root?.panel(detents: [.fraction(0.86), .large], make: { [store] finish in
            AnyView(GoalsPanel(kcal: store.goals.kcal, protein: Int(store.goals.protein), target: profile?.target_weight_kg, weeks: weeks,
                               weight: weight, strengthKcal: Int(Activity.strength(weight)), finish: finish))
        }, done: { [weak self] out in
            guard let self, let kcal = out["kcal"] as? Int, let protein = out["protein"] as? Int else { return }
            if let target = out["target"] as? Double {
                var next = profile ?? Profile()
                next.weight_kg = profile?.weight_kg ?? weight ?? target
                next.target_weight_kg = target
                next.target_date = Day.add(self.today, (out["weeks"] as? Int ?? 12) * 7)
                next.goal = target < (weight ?? target) ? "lose_weight" : "gain_weight"
                next.created_at = profile?.created_at ?? ISO8601DateFormatter().string(from: Date())
                next.tdee = profile?.tdee ?? Double(kcal)
                next.daily_calorie_goal = Double(kcal)
                self.store.setProfile(next)
            } else if var next = profile, next.target_weight_kg != nil {
                next.target_weight_kg = nil
                next.target_date = nil
                self.store.setProfile(next)
            }
            withAnimation(.snappy) { self.store.setGoals(kcal: Double(kcal), protein: Double(protein)) }
        })
    }

    func weigh() {
        root?.panel(make: { [store] in AnyView(WeightPanel(value: store.weight ?? 75, finish: $0)) }, done: { [weak self] out in
            guard let value = P.num(out, "value") else { return }
            withAnimation(.snappy) { self?.store.setWeight((value * 10).rounded() / 10) }
        })
    }

    func steps() {
        let key = day
        root?.panel(make: { [store] in
            AnyView(StepsPanel(value: Double(store.activity(on: key).steps), weight: store.weight, finish: $0))
        }, done: { [weak self] out in
            guard let value = P.num(out, "value") else { return }
            withAnimation(.snappy) { self?.store.setSteps(key, Int(value)) }
        })
    }
}

/// Kořen appky: SwiftUI obrazovky a nad nimi maskot.
final class RootController: UIViewController {
    private let store: AppStore
    private let ui: AppUI
    private(set) var dock: MascotDock?
    private var flying = false

    init() {
        let store = AppStore.live()
        self.store = store
        ui = AppUI(store: store)
        super.init(nibName: nil, bundle: nil)
        ui.root = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) se nepoužívá") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.addSubview(ThemeAnchor())
        view.backgroundColor = UIColor(Color.ground)
        let host = UIHostingController(rootView: RootView().environment(store).environment(ui))
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard dock == nil, view.window != nil, view.bounds.width > 0 else { return }
        let dock = MascotDock(in: view)
        self.dock = dock
        dock.onTap = { [weak self] in self?.ui.compose(morph: true) }
        syncMascot()
        remind()
    }

    /// Nekonečno odlétá na místo: maskot vyskočí ze svého místa v liště.
    func leaving() {
        flying = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in self?.syncMascot() }
    }

    func started() {
        guard !ui.ready else { return }
        ui.ready = true
        NotificationCenter.default.addObserver(self, selector: #selector(quickLog), name: QuickLog.notification, object: nil)
        quickLog()
        if let screen = Launch.value("-screen") { demo(screen) }
    }

    @objc private func quickLog() {
        guard QuickLog.take(), presentedViewController == nil else { return }
        ui.show(day: ui.today)
        ui.compose("text")
    }

    func syncMascot() {
        guard let dock else { return }
        let total = store.totals[ui.today]
        let mood: MascotMood = (total?.protein ?? 0) >= store.goals.protein ? .success : (total?.meals ?? 0) > 0 ? .progress : .calm
        dock.update(mood: mood, hidden: !flying, feed: store.fed)
    }

    func remind() {
        Reminders.reschedule(lastMeal: store.meals(on: ui.today).first?.time)
    }

    // MARK: Panely

    /// Panel otevírá SwiftUI .sheet z průhledné vrstvy; ze zápisu přes maskota okno vyroste z něj.
    func panel(morph: Bool = false, detents: Set<PresentationDetent> = [.medium, .large],
               make: (@escaping ([String: Any]?) -> Void) -> AnyView, done: @escaping ([String: Any]) -> Void) {
        guard presentedViewController == nil else { return }
        var source: MascotSource?
        if morph, let dock, dock.consumeMorphTap() {
            source = MascotSource(model: dock.model, center: dock.windowCenter())
            dock.beginMorph()
        }
        let morphed = source != nil
        let box = SheetResult { [weak self] result in
            if morphed { self?.dock?.endMorph() }
            self?.ui.covered = false
            if (result["cancelled"] as? Bool) != true { done(result) }
        }
        let content = make { box.finish($0) }
            .tint(Color.accent)
            .environment(\.locale, Locale(identifier: "cs_CZ"))
            .presentationDetents(detents)
            .presentationDragIndicator(.visible)
        let overlay = UIHostingController(rootView: SheetPresenter(model: box.model, content: AnyView(content), mascot: source) { [weak box] in
            box?.didDismiss()
        })
        overlay.view.backgroundColor = .clear
        overlay.modalPresentationStyle = .overFullScreen
        box.host = overlay
        ui.covered = true
        Haptics.play("light")
        present(overlay, animated: false)
    }

    /// Obrazovky pro snímky ze simulátoru.
    private func demo(_ screen: String) {
        let result = [Portion(key: "r1", name: "Kuřecí prsa, pečená", unit: .grams, baseGrams: 100, per: Macros(kcal: 165, protein: 31), defaultAmount: 200),
                      Portion(key: "r2", name: "Rýže jasmínová, vařená", unit: .grams, baseGrams: 100, per: Macros(kcal: 130, protein: 2.7), defaultAmount: 150)]
        switch screen {
        case "theme": DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { ThemeController.shared.toggle(reduceMotion: false) }
        case "week": ui.tab = .week
        case "weight": ui.tab = .weight
        case "foods": ui.tab = .foods
        case "past": ui.day = Day.add(ui.today, -1)
        case "compose": ui.compose()
        case "compose-photo": ui.compose("photo")
        case "compose-saved": ui.compose("saved")
        case "compose-loading": ui.compose("demo-loading")
        case "compose-error": ui.compose("demo-error")
        case "compose-missing": ui.compose("demo-missing")
        case "compose-result": ui.compose(preview: result)
        case "goals": ui.goals()
        case "weigh": ui.weigh()
        case "steps": ui.steps()
        case "newfood": ui.newFood()
        case "grams": if let food = store.data.customFoods.first { ui.amount(Portion(food: food)) }
        case "meal": if let meal = store.meals(on: ui.today).first { ui.open(meal) }
        case "toast": if let meal = store.meals(on: ui.today).first { ui.delete(meal) }
        default: break
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppUI.self) private var ui
    @Environment(\.scenePhase) private var phase

    /// Prostřední místo v liště patří maskotovi. Klepnutí vedle něj otevře zápis taky.
    private var tab: Binding<AppTab> {
        Binding(get: { ui.tab }, set: { next in
            if next == .log { ui.compose() } else {
                if next == .today, ui.tab == .today { withAnimation(.snappy) { ui.day = ui.today } }
                ui.tab = next
            }
        })
    }

    private struct Mood: Equatable { var protein: Double; var meals: Int; var goal: Double; var fed: Int; var today: String }
    private var mood: Mood {
        let t = store.totals[ui.today]
        return Mood(protein: t?.protein ?? 0, meals: t?.meals ?? 0, goal: store.goals.protein, fed: store.fed, today: ui.today)
    }

    var body: some View {
        TabView(selection: tab) {
            Tab("Dnes", systemImage: "infinity", value: AppTab.today) { TodayView() }
            Tab("Týden", systemImage: "calendar", value: AppTab.week) { WeekView() }
            Tab(value: AppTab.log) { Color.ground } label: { Text(" ") }
            Tab("Váha", systemImage: "scalemass", value: AppTab.weight) { WeightView() }
            Tab("Jídla", systemImage: "fork.knife", value: AppTab.foods) { FoodsView() }
        }
        .tint(Color.accent)
        .environment(\.locale, Locale(identifier: "cs_CZ"))
        .overlay(alignment: .bottom) { toast }
        .overlay {
            if !ui.ready {
                IntroView(engine: ui.infinity, home: { ui.infinityFrame }, leaving: { ui.root?.leaving() }, done: { ui.root?.started() })
            }
        }
        .onChange(of: mood) { old, new in
            ui.root?.syncMascot()
            if old.meals != new.meals || old.today != new.today { ui.root?.remind() }
        }
        .onChange(of: phase) { _, now in if now == .active { ui.refreshDay() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in ui.refreshDay() }
    }

    @ViewBuilder private var toast: some View {
        if let item = ui.toast {
            HStack(spacing: 14) {
                Text(item.text).font(.subheadline.weight(.medium)).lineLimit(1)
                if let undo = item.undo {
                    Button("Vrátit") {
                        Haptics.play("light")
                        withAnimation(.snappy) { undo(); ui.toast = nil }
                    }
                    .font(.subheadline.weight(.bold))
                    .frame(minHeight: 44)
                }
            }
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 18)
            .frame(minHeight: 46)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.horizontal, 20)
            .padding(.bottom, 92)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: item.id) {
                AccessibilityNotification.Announcement(item.text).post()
                try? await Task.sleep(for: .seconds(4.2))
                guard !Task.isCancelled else { return }
                withAnimation(.snappy(duration: 0.2)) { if ui.toast == item { ui.toast = nil } }
            }
        }
    }
}

extension View {
    /// Obsah nesmí končit pod maskotem a maskot se veze s posunem stránky.
    /// Horní řádek patří stránce a odjede s ní, pod hodinami zůstane jen jemný závoj.
    func screenScroll(_ ui: AppUI) -> some View {
        contentMargins(.bottom, 56, for: .scrollContent)
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, y in ui.root?.dock?.scrolled(y) }
            .background(Color.ground.ignoresSafeArea())
            .overlay(alignment: .top) {
                Color.clear.frame(height: 6)
                    .background(LinearGradient(stops: [.init(color: .ground, location: 0), .init(color: .ground.opacity(0.92), location: 0.75),
                                                       .init(color: .ground.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom),
                                ignoresSafeAreaEdges: .top)
                    .allowsHitTesting(false)
            }
            .toolbar(.hidden, for: .navigationBar)
    }
}

/// Nadpis obrazovky a její tlačítka. Je součást obsahu, takže s ním odjede.
struct ScreenHeader<Actions: View>: View {
    let title: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.display(24)).foregroundStyle(Color.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            actions
        }
        .frame(minHeight: 48)
        .padding(.top, 6)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

struct HeaderButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.body.weight(.medium)).frame(width: 30, height: 30)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(title)
    }
}
