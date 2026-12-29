import Foundation

// Stejné názvy polí jako web, takže se web i nativní soubor čtou jedním kódem.
// Čtení je shovívavé: chybějící pole dostane výchozí hodnotu a jeden vadný záznam neshodí zbytek.

extension KeyedDecodingContainer {
    func double(_ key: Key) -> Double? {
        guard let v = try? decodeIfPresent(Double.self, forKey: key), v.isFinite else { return nil }
        return v
    }
    func string(_ key: Key) -> String? { try? decodeIfPresent(String.self, forKey: key) }
    func bool(_ key: Key) -> Bool? { try? decodeIfPresent(Bool.self, forKey: key) }
    func list<T: Decodable>(_ key: Key) -> [T] {
        ((try? decodeIfPresent([Lossy<T>].self, forKey: key)) ?? []).compactMap(\.value)
    }
}

struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

struct Macros: Codable, Equatable {
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fibre: Double
    var sugar: Double

    enum CodingKeys: String, CodingKey { case kcal, protein, carbs, fat, fibre, sugar }

    init(kcal: Double = 0, protein: Double = 0, carbs: Double = 0, fat: Double = 0, fibre: Double = 0, sugar: Double = 0) {
        self.kcal = kcal; self.protein = protein; self.carbs = carbs
        self.fat = fat; self.fibre = fibre; self.sugar = sugar
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kcal: c.double(.kcal) ?? 0, protein: c.double(.protein) ?? 0, carbs: c.double(.carbs) ?? 0,
                  fat: c.double(.fat) ?? 0, fibre: c.double(.fibre) ?? 0, sugar: c.double(.sugar) ?? 0)
    }

    static func + (a: Macros, b: Macros) -> Macros {
        Macros(kcal: a.kcal + b.kcal, protein: a.protein + b.protein, carbs: a.carbs + b.carbs,
               fat: a.fat + b.fat, fibre: a.fibre + b.fibre, sugar: a.sugar + b.sugar)
    }

    static func sum(_ list: [Macros]) -> Macros { list.reduce(Macros(), +) }

    func scaled(_ k: Double) -> Macros {
        func one(_ v: Double) -> Double { jsRound(v * k * 10) / 10 }
        return Macros(kcal: jsRound(kcal * k), protein: one(protein), carbs: one(carbs), fat: one(fat), fibre: one(fibre), sugar: one(sugar))
    }
}

/// Zaokrouhlení jako Math.round na webu.
func jsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

struct FoodItem: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var grams: Double?
    /// objem v ml u položek s hodnotami na 100 ml (pak gramy chybí)
    var ml: Double?
    var macros: Macros

    enum CodingKeys: String, CodingKey { case id, name, grams, ml }

    init(id: String = UUID().uuidString, name: String, grams: Double? = nil, ml: Double? = nil, macros: Macros) {
        self.id = id; self.name = name; self.grams = grams; self.ml = ml; self.macros = macros
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: c.string(.id) ?? UUID().uuidString, name: c.string(.name) ?? "Jídlo",
                  grams: c.double(.grams), ml: c.double(.ml), macros: try Macros(from: decoder))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(grams, forKey: .grams)
        try c.encodeIfPresent(ml, forKey: .ml)
        try macros.encode(to: encoder)
    }
}

struct Meal: Codable, Equatable, Identifiable {
    var id: String
    /// milisekundy od 1970 jako na webu
    var timestamp: Double
    /// YYYY-MM-DD
    var date: String
    var items: [FoodItem]
    var total: Macros
    var comment: String

    enum CodingKeys: String, CodingKey { case id, timestamp, date, items, total, comment }

    init(id: String = UUID().uuidString, timestamp: Double, date: String, items: [FoodItem], comment: String = "") {
        self.id = id; self.timestamp = timestamp; self.date = date; self.items = items
        self.total = Macros.sum(items.map(\.macros)); self.comment = comment
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date)
        id = c.string(.id) ?? UUID().uuidString
        timestamp = c.double(.timestamp) ?? Day.parse(date).timeIntervalSince1970 * 1000
        items = c.list(.items)
        total = (try? c.decodeIfPresent(Macros.self, forKey: .total)) ?? Macros.sum(items.map(\.macros))
        comment = c.string(.comment) ?? ""
    }

    var name: String {
        let text = items.map { displayFoodName($0.name) }.joined(separator: ", ")
        return text.isEmpty ? "Jídlo" : text
    }
    var grams: Double { items.reduce(0) { $0 + ($1.grams ?? 0) } }
    var ml: Double { items.reduce(0) { $0 + ($1.ml ?? 0) } }
    var time: Date { Date(timeIntervalSince1970: timestamp / 1000) }
}

struct CustomFood: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var macrosPerServing: Macros
    var unit: String?
    var servingGrams: Double?
    var maxServings: Double?
    var servingLabel: String?
    var source: String?
    var locked: Bool?

    static let presets: [CustomFood] = [
        CustomFood(id: "preset-chicken-breast-raw-cz", name: "Kuřecí prsa, syrová",
                   macrosPerServing: Macros(kcal: 102, protein: 22.8, fat: 1.2),
                   unit: "grams", servingGrams: 100, source: "Česká databáze složení potravin", locked: true),
        CustomFood(id: "preset-protein-33g", name: "Protein, 1 odměrka",
                   macrosPerServing: Macros(kcal: 125, protein: 24.4, carbs: 1.8, fat: 2, fibre: 1, sugar: 1.4),
                   unit: "serving", servingGrams: 33, maxServings: 3, source: "Hodnoty z etikety", locked: true),
        CustomFood(id: "preset-egg-m-cz", name: "Vejce M",
                   macrosPerServing: Macros(kcal: 72, protein: 6.5, carbs: 0.7, fat: 4.8, sugar: 0.2),
                   unit: "serving", servingGrams: 52, maxServings: 6, servingLabel: "ks",
                   source: "Česká databáze složení potravin (NutriDatabáze)", locked: true)
    ]

    static func withPresets(_ foods: [CustomFood]) -> [CustomFood] {
        presets.filter { p in !foods.contains { $0.id == p.id } } + foods
    }
}

struct DayActivity: Codable, Equatable {
    var strength = false
    var steps = 0

    enum CodingKeys: String, CodingKey { case strength, steps }

    init(strength: Bool = false, steps: Int = 0) { self.strength = strength; self.steps = steps }

    /// Starší data měla kroky jako ano/ne; ano znamenalo 10 000.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        strength = c.bool(.strength) ?? false
        if c.bool(.steps) == true { steps = 10000 } else { steps = max(0, Int(jsRound(min(1_000_000, c.double(.steps) ?? 0)))) }
    }
}

struct WeightEntry: Codable, Equatable {
    var date: String
    var weight_kg: Double
}

struct Profile: Codable, Equatable {
    var weight_kg: Double?
    var target_weight_kg: Double?
    var target_date: String?
    var goal: String?
    var created_at: String?
    var tdee: Double?
    var daily_calorie_goal: Double?
}

/// Všechno, co appka ukládá.
struct AppData: Codable, Equatable {
    var meals: [Meal] = []
    var customFoods: [CustomFood] = CustomFood.presets
    var goals = Macros(kcal: 2250, protein: 140, carbs: 265, fat: 70, fibre: 30, sugar: 50)
    var activity: [String: DayActivity] = [:]
    var weights: [WeightEntry] = []
    var profile: Profile?
    var reviewSeen: String?
    /// data ze staré webové verze už jsou převedená
    var migrated = false
    var migrationTries = 0

    enum CodingKeys: String, CodingKey { case meals, customFoods, goals, activity, weights, profile, reviewSeen, migrated, migrationTries }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        meals = c.list(.meals)
        customFoods = CustomFood.withPresets(c.list(.customFoods))
        if let g = try? c.decodeIfPresent(Macros.self, forKey: .goals), g.kcal > 0 { goals = g }
        let days = (try? c.decodeIfPresent([String: Lossy<DayActivity>].self, forKey: .activity)) ?? [:]
        activity = days.compactMapValues(\.value)
        weights = c.list(.weights)
        profile = try? c.decodeIfPresent(Profile.self, forKey: .profile)
        reviewSeen = c.string(.reviewSeen)
        migrated = c.bool(.migrated) ?? false
        migrationTries = Int(c.double(.migrationTries) ?? 0)
    }

    /// Poslední zapsaná váha, jinak výchozí z profilu.
    var currentWeight: Double? { weights.last?.weight_kg ?? profile?.weight_kg }
}

func displayFoodName(_ value: String) -> String {
    value.replacingOccurrences(of: "\\s+[—–-]\\s+", with: ", ", options: .regularExpression)
        .replacingOccurrences(of: ",\\s*\\d+(?:[.,]\\d+)?\\s*g$", with: "", options: [.regularExpression, .caseInsensitive])
}

// MARK: - Porce

/// Jednotný zdroj porce: uložené jídlo, naposledy zapsaná položka nebo návrh od AI.
struct Portion: Identifiable, Equatable {
    enum Unit { case grams, serving }
    var key: String
    var name: String
    var unit: Unit
    /// gramy: hodnoty `per` platí pro baseGrams; porce: `per` je jedna porce o baseGrams
    var baseGrams: Double
    var per: Macros
    var defaultAmount: Double
    var maxServings: Double?
    var servingLabel: String?
    var isMl = false
    var id: String { key }

    var pieces: Bool { servingLabel == "ks" }
    var unitText: String { unit == .grams ? (isMl ? "ml" : "g") : pieces ? "ks" : "×" }

    init(key: String, name: String, unit: Unit, baseGrams: Double, per: Macros, defaultAmount: Double,
         maxServings: Double? = nil, servingLabel: String? = nil, isMl: Bool = false) {
        self.key = key; self.name = name; self.unit = unit; self.baseGrams = baseGrams; self.per = per
        self.defaultAmount = defaultAmount; self.maxServings = maxServings; self.servingLabel = servingLabel; self.isMl = isMl
    }

    init(food: CustomFood) {
        let base = (food.servingGrams ?? 0) > 0 ? food.servingGrams! : 100
        if food.unit == "serving" {
            self.init(key: "food:\(food.id)", name: displayFoodName(food.name), unit: .serving, baseGrams: base, per: food.macrosPerServing,
                      defaultAmount: food.servingLabel == "ks" ? 2 : 1, maxServings: food.maxServings ?? 4, servingLabel: food.servingLabel ?? "odměrka")
        } else {
            self.init(key: "food:\(food.id)", name: displayFoodName(food.name), unit: .grams, baseGrams: base, per: food.macrosPerServing, defaultAmount: base)
        }
    }

    init(item: FoodItem) {
        let name = displayFoodName(item.name)
        let key = "item:\(name.lowercased())"
        if let ml = item.ml, ml > 0 {
            self.init(key: key, name: name, unit: .grams, baseGrams: ml, per: item.macros, defaultAmount: ml, isMl: true)
        } else if let g = item.grams, g > 0 {
            self.init(key: key, name: name, unit: .grams, baseGrams: g, per: item.macros, defaultAmount: g)
        } else {
            self.init(key: key, name: name, unit: .serving, baseGrams: 0, per: item.macros, defaultAmount: 1, maxServings: 4, servingLabel: "porce")
        }
    }

    func macros(_ amount: Double) -> Macros { per.scaled(unit == .grams ? amount / max(1, baseGrams) : amount) }

    func item(_ amount: Double, id: String = UUID().uuidString) -> FoodItem {
        if unit == .grams && isMl { return FoodItem(id: id, name: name, ml: jsRound(amount * 10) / 10, macros: macros(amount)) }
        let g = jsRound(unit == .grams ? amount : baseGrams * amount)
        return FoodItem(id: id, name: name, grams: g > 0 ? g : nil, macros: macros(amount))
    }

    func label(_ amount: Double) -> String {
        if unit == .grams { return "\(num(amount, 0)) \(unitText)" }
        let head = pieces ? "\(num(amount)) ks" : "\(num(amount))× \(servingLabel ?? "porce")"
        return baseGrams > 0 ? "\(head), \(num(baseGrams * amount, 0)) g" : head
    }

    /// Popis pro panely Zapsat jídlo a Detail jídla.
    func spec(_ amount: Double, key: String? = nil) -> [String: Any] {
        let grams = unit == .grams
        let k = grams ? 1 / max(1, baseGrams) : 1
        let presets: [Double]
        if grams {
            let base: [Double] = isMl ? [100, 200, 250, 330, 500] : [50, 100, 150, 200, 250, 300]
            presets = Set(base + [jsRound(baseGrams), jsRound(defaultAmount)]).filter { $0 > 0 }.sorted()
        } else {
            presets = (1...max(1, Int(maxServings ?? 4))).map(Double.init)
        }
        var out: [String: Any] = [
            "key": key ?? self.key, "name": name, "unit": unitText, "amount": amount, "value": amount,
            "min": grams ? 5.0 : pieces ? 1.0 : 0.5, "max": grams ? 2000.0 : pieces ? 20.0 : 10.0, "step": grams ? 5.0 : pieces ? 1.0 : 0.5,
            "presets": presets, "proteinPerUnit": per.protein * k, "kcalPerUnit": per.kcal * k
        ]
        if !grams && baseGrams > 0 { out["gramsPerUnit"] = baseGrams }
        return out
    }

    /// Naposledy zapsané položky (nejnovější první, bez duplicit) doplněné o uložená jídla.
    static func quick(_ meals: [Meal], _ foods: [CustomFood], limit: Int = 4) -> [Portion] {
        var seen = Set<String>()
        var out: [Portion] = []
        func push(_ p: Portion) {
            guard out.count < limit, seen.insert(p.name.lowercased()).inserted else { return }
            out.append(p)
        }
        for meal in meals.sorted(by: { $0.timestamp > $1.timestamp }) {
            meal.items.forEach { push(Portion(item: $0)) }
            if out.count >= limit { break }
        }
        foods.forEach { push(Portion(food: $0)) }
        return out
    }
}
