import SwiftUI
import Observation

@MainActor @Observable
final class AppStore {
    enum Migration { case idle, done, failed }

    private(set) var data = AppData()
    /// poslední zápis na disk selhal
    private(set) var saveFailed = false
    private(set) var migration = Migration.idle
    /// zvedne se po každém novém jídle na dnešek, maskot ho sní
    private(set) var fed = 0

    @ObservationIgnored private let file: URL?

    /// file = nil: jen paměť (snímky, testy)
    init(file: URL?) { self.file = file }

    static func live() -> AppStore {
        if let demo = Launch.demo {
            let store = AppStore(file: nil)
            store.data = Demo.data(demo)
            if demo == "failed" { store.migration = .failed }
            return store
        }
        let dir = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appending(path: "eternity.json")
        if Launch.has("-resetNative") { try? FileManager.default.removeItem(at: file) }
        let store = AppStore(file: file)
        store.load()
        return store
    }

    private func load() {
        guard let file, let raw = try? Data(contentsOf: file) else { return }
        do {
            data = try JSONDecoder().decode(AppData.self, from: raw)
        } catch {
            // poškozený soubor nepřepsat, odložit bokem
            let aside = file.deletingPathExtension().appendingPathExtension("vadny-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: aside)
        }
    }

    private func change(_ edit: (inout AppData) -> Void) {
        edit(&data)
        guard let file else { return }
        do {
            try JSONEncoder().encode(data).write(to: file, options: .atomic)
            saveFailed = false
        } catch { saveFailed = true }
    }

    // MARK: Převod z webové verze

    /// Zkouší se při každém startu, dokud se data nenajdou. Původní data ve webové části zůstávají.
    func migrate(in view: UIView) async {
        guard file != nil, !data.migrated, data.migrationTries < 8 else { return }
        guard let web = await WebImport.read(in: view) else { migration = .failed; return }
        guard web[WebImport.mealsKey] != nil || web[WebImport.weightsKey] != nil else {
            migration = .idle
            change { $0.migrationTries += 1 }
            return
        }
        WebImport.backUp(web)
        guard let old = WebImport.parse(web) else { migration = .failed; return }
        change { $0 = $0.merged(old) }
        migration = .done
    }

    // MARK: Čtení

    var goals: Macros { data.goals }
    var weight: Double? { data.currentWeight }
    var totals: [String: DayTotal] { dayTotals(data.meals) }
    var series: [TrendPoint] { Trend.series(data.weights) }

    func meals(on day: String) -> [Meal] { data.meals.filter { $0.date == day }.sorted { $0.timestamp > $1.timestamp } }
    func activity(on day: String) -> DayActivity { data.activity[day] ?? DayActivity() }
    func kcalGoal(on day: String) -> Double { data.goals.kcal + Activity.bonus(data.activity[day], weight) }
    func budget(_ totals: [String: DayTotal]) -> WeekBudget {
        WeekBudget(today: Day.today, totals: totals, activity: data.activity, base: data.goals.kcal, weight: weight)
    }

    // MARK: Změny

    /// Čas zápisu pro daný den: teď, u jiného dne stejná hodina toho dne.
    static func stamp(_ day: String) -> Double {
        let now = AppClock.now
        guard day != Day.key(now) else { return now.timeIntervalSince1970 * 1000 }
        let t = Day.calendar.dateComponents([.hour, .minute], from: now)
        let date = Day.calendar.date(bySettingHour: t.hour ?? 12, minute: t.minute ?? 0, second: 0, of: Day.parse(day)) ?? Day.parse(day)
        return date.timeIntervalSince1970 * 1000
    }

    @discardableResult
    func log(_ items: [FoodItem], day: String, comment: String = "") -> Meal {
        let meal = Meal(timestamp: Self.stamp(day), date: day, items: items, comment: comment)
        save(meal)
        return meal
    }

    /// Nové jídlo přidá, existující přepíše.
    func save(_ meal: Meal) {
        let new = !data.meals.contains { $0.id == meal.id }
        change { d in
            d.meals.removeAll { $0.id == meal.id }
            d.meals.append(meal)
        }
        if new && meal.date == Day.today { fed += 1 }
    }

    func copy(_ meal: Meal, to day: String) -> Meal {
        log(meal.items.map { FoodItem(name: $0.name, grams: $0.grams, ml: $0.ml, macros: $0.macros) }, day: day, comment: meal.comment)
    }

    func remove(_ id: String) { change { $0.meals.removeAll { $0.id == id } } }
    func toggleStrength(_ day: String) { change { $0.activity[day, default: DayActivity()].strength.toggle() } }
    func setSteps(_ day: String, _ steps: Int) { change { $0.activity[day, default: DayActivity()].steps = max(0, steps) } }
    func setGoals(kcal: Double, protein: Double) { change { $0.goals.kcal = kcal; $0.goals.protein = protein } }
    func setProfile(_ profile: Profile) { change { $0.profile = profile } }
    func seeReview(_ week: String) { if data.reviewSeen != week { change { $0.reviewSeen = week } } }

    func setWeight(_ kg: Double) {
        let day = Day.today
        change { d in
            d.weights.removeAll { $0.date == day }
            d.weights.append(WeightEntry(date: day, weight_kg: kg))
            d.weights.sort { $0.date < $1.date }
        }
    }

    func add(_ food: CustomFood) { change { $0.customFoods.append(food) } }
    func removeFood(_ id: String) { change { $0.customFoods.removeAll { $0.id == id && $0.locked != true } } }
    func rename(_ id: String, _ name: String) {
        change { d in if let i = d.customFoods.firstIndex(where: { $0.id == id }) { d.customFoods[i].name = name } }
    }

    /// Celé jídlo jako jedna uložená porce.
    func saveAsFood(name: String, total: Macros, grams: Double) {
        add(CustomFood(id: UUID().uuidString, name: name, macrosPerServing: total, unit: grams > 0 ? "grams" : "serving",
                       servingGrams: grams > 0 ? jsRound(grams) : nil, maxServings: grams > 0 ? nil : 4))
    }
}

extension AppData {
    /// Přidá data ze staré verze. Co už je v nativní, má přednost.
    func merged(_ old: AppData) -> AppData {
        var out = self
        let ids = Set(meals.map(\.id)), foods = Set(customFoods.map(\.id)), dates = Set(weights.map(\.date))
        out.meals = old.meals.filter { !ids.contains($0.id) } + meals
        out.customFoods = customFoods + old.customFoods.filter { !foods.contains($0.id) }
        out.activity = old.activity.merging(activity) { _, mine in mine }
        out.weights = (old.weights.filter { !dates.contains($0.date) } + weights).sorted { $0.date < $1.date }
        // cíle ještě nikdo v nativní verzi neměnil → platí ty staré
        if goals == AppData().goals { out.goals = old.goals }
        out.profile = profile ?? old.profile
        out.reviewSeen = reviewSeen ?? old.reviewSeen
        out.migrated = true
        return out
    }
}

/// Ukázková data pro snímky. Nejsou ničí skutečná.
enum Demo {
    static func data(_ mode: String) -> AppData {
        var d = AppData()
        d.migrated = true
        guard mode != "empty", mode != "failed" else { return d }
        let today = Day.today
        let foods: [(String, Double, Double, Double)] = [
            ("Vejce a žitný chléb", 420, 30, 260), ("Kuřecí prsa, rýže, zelenina", 640, 55, 480), ("Protein a banán", 310, 26, 160),
            ("Tvaroh s ovocem", 280, 32, 300), ("Hovězí guláš, knedlík", 780, 38, 520), ("Ovesná kaše s whey", 450, 34, 340),
            ("Losos, brambory", 690, 42, 430), ("Reese's košíčky", 210, 5, 42)]
        func meal(_ day: String, _ i: Int, _ f: Int, _ k: Double) -> Meal {
            let food = foods[f % foods.count]
            let time = Day.parse(day).addingTimeInterval(Double(i * 4 - 4) * 3600 + Double(i * 7 + 10) * 60)
            return Meal(id: "demo-\(day)-\(i)", timestamp: time.timeIntervalSince1970 * 1000, date: day,
                        items: [FoodItem(id: "\(day)-\(i)", name: food.0, grams: jsRound(food.3 * k), macros: Macros(kcal: food.1, protein: food.2).scaled(k))])
        }
        if mode == "one" {
            d.meals = [meal(today, 0, 0, 1)]
            d.weights = [WeightEntry(date: today, weight_kg: 84.6)]
            return d
        }
        let heavy = mode == "heavy"
        for n in stride(from: heavy ? 120 : 26, through: 0, by: -1) {
            if !heavy && [2, 11, 17].contains(n) { continue }
            let day = Day.add(today, -n)
            let count = n == 0 ? (heavy ? 7 : 2) : 3 + n % 2
            for i in 0..<count { d.meals.append(meal(day, n == 0 && heavy ? 0 : i, n * 3 + i * 5, 1.05 + Double((n * 7 + i * 3) % 6) / 10)) }
            if n == 0 && heavy { for i in 0..<count { d.meals[d.meals.count - 1 - i].id += "-\(i)" } }
            d.activity[day] = DayActivity(strength: [0, 2, 4].contains(Day.weekday(day)), steps: n == 0 ? 8500 : 3000 + (n * 1700) % 11000)
        }
        let start = heavy ? 92.4 : 85.6, span = heavy ? 200 : 30
        for n in stride(from: span, through: 1, by: -1) where n % 5 != 2 {
            let noise = Double((n * 37) % 11 - 5) / 10
            d.weights.append(WeightEntry(date: Day.add(today, -n), weight_kg: jsRound((start - Double(span - n) * 0.064 + noise) * 10) / 10))
        }
        d.profile = Profile(weight_kg: start, target_weight_kg: 80, target_date: Day.add(today, 140), goal: "lose_weight", tdee: 2600, daily_calorie_goal: 2250)
        return d
    }
}
