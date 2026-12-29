import XCTest
@testable import Eternity

/// Stejná ručně spočítaná čísla jako scripts/calc.test.mjs u webu.
final class CalcTests: XCTestCase {
    private func totals(_ d: [String: Double]) -> [String: DayTotal] { d.mapValues { DayTotal(kcal: $0, protein: 0, meals: 1) } }

    func testDates() {
        XCTAssertEqual(Day.monday("2026-12-13"), "2026-12-07")
        XCTAssertEqual(Day.isoWeek("2026-12-31"), "2026-W53")
        XCTAssertEqual(Day.isoWeek("2027-01-03"), "2026-W53")
        XCTAssertEqual(Day.isoWeek("2027-01-04"), "2027-W01")
        XCTAssertEqual(Day.diff("2026-10-24", "2026-10-26"), 2)
    }

    func testTrend() {
        let s = Trend.series([.init(date: "2026-12-01", weight_kg: 80), .init(date: "2026-12-03", weight_kg: 82)])
        XCTAssertEqual(s.count, 3)
        XCTAssertEqual(s[1].trend, 80.1, accuracy: 1e-6)
        XCTAssertNil(s[1].weight)
        XCTAssertEqual(s[2].trend, 80.29, accuracy: 1e-6)
        XCTAssertNil(Trend.at(s, "2026-11-30"))
        XCTAssertEqual(Trend.at(s, "2026-12-31") ?? 0, 80.29, accuracy: 1e-6)
        XCTAssertEqual(Trend.series([.init(date: "2026-12-01", weight_kg: 80)]).count, 1)
        XCTAssertTrue(Trend.series([]).isEmpty)
    }

    func testPaceAndTarget() {
        let s = (0..<20).map { TrendPoint(date: Day.add("2026-11-01", $0), trend: 90 - 0.1 * Double($0)) }
        XCTAssertEqual(Trend.pace(s) ?? 0, -0.7, accuracy: 1e-9)
        XCTAssertNil(Trend.pace(Array(s.prefix(5))))
        XCTAssertEqual(Trend.estimate(84, -0.5, 80, from: "2026-12-08"), .date("2027-02-02"))
        XCTAssertEqual(Trend.estimate(84, 0.1, 80, from: "2026-12-08"), .off)
        XCTAssertEqual(Trend.estimate(84, -0.03, 80, from: "2026-12-08"), .off)
        XCTAssertEqual(Trend.estimate(80.1, -0.5, 80, from: "2026-12-08"), .reached)
    }

    func testSmartGoal() {
        let today = "2026-12-08", first = Day.add(today, -21)
        let t = totals(Dictionary(uniqueKeysWithValues: (0..<21).map { (Day.add(first, $0), 2000) }))
        let s = (0..<22).map { TrendPoint(date: Day.add(first, $0 - 1), trend: 85 - 0.6 * Double($0) / 21) }
        let w = [0, 7, 14, 20].map { WeightEntry(date: Day.add(first, $0), weight_kg: 85) }
        guard case .ready(let tdee, _, _, let days, _) = SmartGoal.estimate(totals: t, weights: w, series: s, today: today) else { return XCTFail("má být hotovo") }
        XCTAssertEqual(days, 21)
        XCTAssertEqual(tdee, 2220, accuracy: 1e-6)
        let few = [WeightEntry(date: "2026-12-01", weight_kg: 85)]
        XCTAssertEqual(SmartGoal.estimate(totals: totals(["2026-12-01": 2000, "2026-12-02": 2100]), weights: few, series: Trend.series(few), today: today),
                       .learning(days: 2, weighIns: 1, needDays: 12, needWeighIns: 3))
        XCTAssertEqual(SmartGoal.recommend(2220, -0.5), 1670)
        XCTAssertEqual(SmartGoal.recommend(1500, -1), 1200)
        let slow = SmartGoal.pace(Profile(target_weight_kg: 80, target_date: "2027-02-16"), trend: 85, today: today)
        XCTAssertEqual(slow.kgPerWeek, -0.5, accuracy: 1e-9)
        XCTAssertFalse(slow.capped)
        let fast = SmartGoal.pace(Profile(target_weight_kg: 70, target_date: "2027-01-12"), trend: 85, today: today)
        XCTAssertEqual(fast.kgPerWeek, -0.85, accuracy: 1e-9)
        XCTAssertTrue(fast.capped)
        XCTAssertEqual(SmartGoal.pace(nil, trend: 85, today: today).kgPerWeek, -0.5)
    }

    func testWeek() {
        let w = WeekBudget(today: "2026-12-09", totals: totals(["2026-12-07": 2200, "2026-12-09": 800]), activity: [:], base: 2000, weight: 80)
        XCTAssertEqual([w.budget, w.eaten, w.remaining, w.recommended], [12000, 3000, 9000, 1960])
        XCTAssertEqual(w.daysLeft, 5)
        XCTAssertEqual(w.days.map(\.status), [.past, .unlogged, .today, .future, .future, .future, .future])
        let over = WeekBudget(today: "2026-12-12", totals: totals(Dictionary(uniqueKeysWithValues: (7...11).map { (String(format: "2026-12-%02d", $0), 3000) })), activity: [:], base: 2000, weight: 80)
        XCTAssertEqual(over.remaining, -1000)
        XCTAssertTrue(over.floored)
        XCTAssertEqual(over.recommended, 1600)
        let active = WeekBudget(today: "2026-12-07", totals: [:], activity: ["2026-12-07": DayActivity(strength: true, steps: 10000)], base: 2000, weight: 75)
        XCTAssertEqual(active.days[0].goal, 2670)
    }

    func testSteps() {
        XCTAssertEqual(Activity.steps(999, 80), 0)
        XCTAssertEqual(Activity.steps(10000, 75), 320)
        XCTAssertEqual(Activity.steps(8500, 82), 290)
    }

    func testReview() {
        let monday = "2026-11-30"
        func review(_ kcal: [Double], protein: Double = 150, _ series: [TrendPoint] = []) -> WeekReview {
            let t = Dictionary(uniqueKeysWithValues: kcal.enumerated().map { (Day.add(monday, $0.offset), DayTotal(kcal: $0.element, protein: protein, meals: 3)) })
            return WeekReview(monday: monday, totals: t, activity: [:], base: 2000, proteinGoal: 140, weight: 80, series: series)
        }
        let down = (0..<10).map { TrendPoint(date: Day.add("2026-11-27", $0), trend: 85 - 0.05 * Double($0), weight: 85) }
        XCTAssertEqual(review(Array(repeating: 1950, count: 7)).verdict, "Týden v suchu. 7/7 dní bílkoviny. Klasika.")
        XCTAssertTrue(review(Array(repeating: 1950, count: 7), protein: 100).verdict.contains("bílkoviny jen 0/7"))
        XCTAssertEqual(review([2000, 2000, 2000, 2000, 2000, 3200, 3000], down).verdict, "Víkend ujel, trend stejně dolů. Pokračuj.")
        XCTAssertTrue(review(Array(repeating: 2400, count: 7)).verdict.contains("Zprasený o ~400 kcal"))
        XCTAssertTrue(review([2000, 2000, 2000]).verdict.contains("Zapsané jen 3 dny"))
        XCTAssertEqual(review(Array(repeating: 1950, count: 7), down).trendDelta ?? 0, -0.35, accuracy: 1e-9)
    }

    func testPortions() {
        let egg = Portion(food: CustomFood.presets[2])
        XCTAssertEqual(egg.defaultAmount, 2)
        XCTAssertEqual(egg.label(3), "3 ks, 156 g")
        XCTAssertEqual(egg.item(2).macros, Macros(kcal: 144, protein: 13, carbs: 1.4, fat: 9.6, sugar: 0.4))
        XCTAssertEqual(egg.item(2).grams, 104)
        let chicken = Portion(food: CustomFood.presets[0]).item(150)
        XCTAssertEqual(chicken.macros.kcal, 153)
        XCTAssertEqual(chicken.macros.protein, 34.2, accuracy: 1e-9)
        XCTAssertEqual(Portion(item: chicken).item(300).macros.kcal, 306)
        let milk = Portion(item: FoodItem(name: "Mléko", ml: 200, macros: Macros(kcal: 94, protein: 6.8)))
        XCTAssertEqual(milk.label(200), "200 ml")
        XCTAssertNil(milk.item(100).grams)
        XCTAssertEqual(milk.item(100).ml, 100)
        XCTAssertEqual(displayFoodName("Kuře - pečené, 200 g"), "Kuře, pečené")
    }

    // MARK: Převod dat z webu

    @MainActor func testWebData() throws {
        let web = [
            WebImport.mealsKey: """
            {"state":{"meals":[{"id":"a","timestamp":1797000000000,"date":"2026-12-11","comment":"x","items":[{"id":"i","name":"Vejce","grams":104,"kcal":144,"protein":13,"carbs":1.4,"fat":9.6,"fibre":0,"sugar":0.4}],"total":{"kcal":144,"protein":13,"carbs":1.4,"fat":9.6,"fibre":0,"sugar":0.4}},{"id":"vadny"},{"id":"b","timestamp":1797003600000,"date":"2026-12-11","items":[{"id":"j","name":"Mléko","ml":200,"kcal":94,"protein":6.8}],"total":{"kcal":94,"protein":6.8}}],"customFoods":[{"id":"f1","name":"Moje kaše","macrosPerServing":{"kcal":300,"protein":20,"carbs":40,"fat":5,"fibre":4,"sugar":9},"unit":"serving","maxServings":4}],"goals":{"kcal":1900,"protein":160,"carbs":200,"fat":60,"fibre":30,"sugar":50},"aiSuggestionsEnabled":true,"activity":{"2026-12-10":{"strength":true,"steps":true},"2026-12-11":{"strength":false,"steps":7500}}},"version":3}
            """,
            WebImport.weightsKey: #"[{"date":"2026-12-02","weight_kg":84.2},{"date":"2026-12-01","weight_kg":84.6}]"#,
            "kalorie:profile:v2": #"{"weight_kg":85,"target_weight_kg":80,"target_date":"2027-03-01","goal":"lose_weight","created_at":"2026-10-01T10:00:00.000Z","tdee":2500,"daily_calorie_goal":1900}"#,
            "eternity:review-seen": "2026-W49"
        ]
        let old = try XCTUnwrap(WebImport.parse(web))
        XCTAssertEqual(old.meals.map(\.id), ["a", "b"])
        XCTAssertEqual(old.meals[1].ml, 200)
        XCTAssertEqual(old.customFoods.count, 4)
        XCTAssertEqual(old.activity["2026-12-10"], DayActivity(strength: true, steps: 10000))
        XCTAssertEqual(old.currentWeight, 84.2)
        XCTAssertEqual(old.profile?.target_weight_kg, 80)

        var mine = AppData()
        mine.meals = [Meal(id: "nove", timestamp: 1, date: "2026-12-29", items: [])]
        let all = mine.merged(old)
        XCTAssertEqual(Set(all.meals.map(\.id)), ["a", "b", "nove"])
        XCTAssertEqual(all.goals.kcal, 1900)
        XCTAssertEqual(all.customFoods.count, 4)
        XCTAssertTrue(all.migrated)
        XCTAssertEqual(all.merged(old).meals.count, 3, "druhý převod nesmí nic zdvojit")
        // vlastní soubor se přečte zpátky stejný
        XCTAssertEqual(try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(all)), all)
        XCTAssertNil(WebImport.parse([WebImport.mealsKey: "rozbité"]))
    }

    @MainActor func testStoreKeepsData() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        let store = AppStore(file: file)
        let meal = store.log([FoodItem(name: "Rohlík", grams: 43, macros: Macros(kcal: 120, protein: 4))], day: Day.today)
        store.setWeight(82.4)
        store.setWeight(82.1)
        XCTAssertEqual(store.data.weights.count, 1)
        store.remove(meal.id)
        store.save(meal)
        store.removeFood(CustomFood.presets[0].id)
        let saved = try JSONDecoder().decode(AppData.self, from: Data(contentsOf: file))
        XCTAssertEqual(saved, store.data)
        XCTAssertEqual(saved.meals, [meal])
        XCTAssertEqual(saved.customFoods.count, 3, "výchozí jídla nejdou smazat")
    }

    /// Stuha musí být souvislá a v křížení projít středem.
    func testInfinityShape() {
        let s = InfinityShape(r: 74, d: 94, width: 23, right: 50)
        XCTAssertEqual(s.point(0).x, 0, accuracy: 1e-6)
        XCTAssertEqual(s.point(s.length).y, 0, accuracy: 1e-6)
        var last = s.point(s.start)
        for v in stride(from: s.start + 1, through: s.end, by: 1) {
            let p = s.point(v)
            XCTAssertEqual(hypot(p.x - last.x, p.y - last.y), 1, accuracy: 0.02)
            last = p
        }
        XCTAssertGreaterThan(s.point(s.start).x, 50)
        XCTAssertGreaterThan(s.point(s.end).x, 50)
    }
}
