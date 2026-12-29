import Foundation

// Výpočty převzaté 1:1 z webu (src/lib). Hlídají je stejné testy na ručně spočítaných číslech.

/// Dny jako klíče YYYY-MM-DD v místním čase. Počítá se s polednem, ať nevadí letní čas.
enum Day {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .iso8601)
        c.locale = Locale(identifier: "cs_CZ")
        c.timeZone = .current
        return c
    }()

    static func parse(_ key: String) -> Date {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return Date(timeIntervalSince1970: 0) }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) ?? Date(timeIntervalSince1970: 0)
    }
    static func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    static func add(_ key: String, _ days: Int) -> String { Self.key(calendar.date(byAdding: .day, value: days, to: parse(key)) ?? parse(key)) }
    static func diff(_ from: String, _ to: String) -> Int { Int((parse(to).timeIntervalSince(parse(from)) / 86400).rounded()) }
    /// 0 = pondělí
    static func weekday(_ key: String) -> Int { (calendar.component(.weekday, from: parse(key)) + 5) % 7 }
    static func monday(_ key: String) -> String { add(key, -weekday(key)) }
    static func week(_ monday: String) -> [String] { (0..<7).map { add(monday, $0) } }
    static func isoWeek(_ key: String) -> String {
        let c = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: parse(key))
        return String(format: "%d-W%02d", c.yearForWeekOfYear ?? 0, c.weekOfYear ?? 0)
    }
    static func text(_ date: Date, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "cs_CZ")
        f.timeZone = .current
        f.dateFormat = format
        return f.string(from: date)
    }
    static func title(_ key: String, _ format: String) -> String {
        let t = text(parse(key), format)
        return t.prefix(1).uppercased() + t.dropFirst()
    }
    static func short(_ key: String) -> String { text(parse(key), "d. M.") }
    static func long(_ key: String) -> String { text(parse(key), "d. MMMM") }
    static var today: String { key(AppClock.now) }
    static let labels = ["Po", "Út", "St", "Čt", "Pá", "So", "Ne"]
}

// MARK: - Trénink a kroky

enum Activity {
    private static func kg(_ w: Double?) -> Double { if let w, w > 25 { return w } else { return 75 } }
    private static func round10(_ v: Double) -> Double { jsRound(v / 10) * 10 }

    /// 60 minut, čistě 4 MET, +15 % po tréninku
    static func strength(_ weight: Double?) -> Double { round10(4 * kg(weight) * 1.15) }
    /// 0,56 kcal/kg/km, krok 0,75 m, pod 1 000 kroků nic
    static func steps(_ steps: Int, _ weight: Double?) -> Double {
        steps < 1000 ? 0 : round10(0.56 * kg(weight) * (Double(steps) * 0.75 / 1000))
    }
    static func bonus(_ day: DayActivity?, _ weight: Double?) -> Double {
        guard let day else { return 0 }
        return (day.strength ? strength(weight) : 0) + steps(day.steps, weight)
    }
}

// MARK: - Týden

struct DayTotal: Equatable { var kcal = 0.0, protein = 0.0, meals = 0 }

struct WeekDay: Identifiable, Equatable {
    enum Status { case past, unlogged, today, future }
    let key: String
    let label: String
    let status: Status
    let eaten: Double
    let protein: Double
    let goal: Double
    var id: String { key }
}

struct WeekBudget {
    var monday = ""
    var days: [WeekDay] = []
    var budget = 0.0, eaten = 0.0, remaining = 0.0
    var daysLeft = 1
    var recommended = 0.0
    var floored = false

    init(today: String, totals: [String: DayTotal], activity: [String: DayActivity], base: Double, weight: Double?) {
        monday = Day.monday(today)
        for (i, key) in Day.week(monday).enumerated() {
            let total = totals[key]
            let goal = base + Activity.bonus(activity[key], weight)
            // minulý den bez zápisu se nepočítá, jinak by dělal falešnou rezervu
            let status: WeekDay.Status = key < today ? (total == nil ? .unlogged : .past) : key == today ? .today : .future
            if status != .unlogged { budget += goal }
            if status == .past || status == .today { eaten += total?.kcal ?? 0 }
            days.append(WeekDay(key: key, label: Day.labels[i], status: status, eaten: total?.kcal ?? 0, protein: total?.protein ?? 0, goal: goal))
        }
        remaining = budget - eaten
        daysLeft = 7 - Day.weekday(today)
        let floor = jsRound(base * 0.8)
        let raw = (remaining + (totals[today]?.kcal ?? 0)) / Double(daysLeft)
        floored = raw < floor
        recommended = jsRound((floored ? floor : raw) / 10) * 10
    }
}

func dayTotals(_ meals: [Meal]) -> [String: DayTotal] {
    var out: [String: DayTotal] = [:]
    for m in meals {
        out[m.date, default: DayTotal()].kcal += m.total.kcal
        out[m.date, default: DayTotal()].protein += m.total.protein
        out[m.date, default: DayTotal()].meals += 1
    }
    return out
}

// MARK: - Trend váhy

struct TrendPoint: Identifiable, Equatable {
    let date: String
    let trend: Double
    var weight: Double?
    var id: String { date }
}

enum TargetEstimate: Equatable { case reached, date(String), off, unknown }

enum Trend {
    static func series(_ entries: [WeightEntry], alpha: Double = 0.1) -> [TrendPoint] {
        var byDate: [String: Double] = [:]
        for e in entries where e.weight_kg > 0 { byDate[e.date] = e.weight_kg }
        let sorted = byDate.sorted { $0.key < $1.key }
        guard let first = sorted.first else { return [] }
        var out = [TrendPoint(date: first.key, trend: first.value, weight: first.value)]
        var trend = first.value
        for i in 1..<max(1, sorted.count) {
            let (prevDate, prev) = sorted[i - 1], (date, weight) = sorted[i]
            let gap = Day.diff(prevDate, date)
            guard gap > 0 else { continue }
            for k in 1...gap {
                trend += alpha * (prev + (weight - prev) * Double(k) / Double(gap) - trend)
                out.append(k == gap ? TrendPoint(date: date, trend: trend, weight: weight) : TrendPoint(date: Day.add(prevDate, k), trend: trend))
            }
        }
        return out
    }

    static func at(_ series: [TrendPoint], _ date: String) -> Double? { series.last { $0.date <= date }?.trend }

    /// kg za týden: lineární regrese za posledních 14 dní
    static func pace(_ series: [TrendPoint]) -> Double? {
        guard series.count >= 2, let last = series.last else { return nil }
        let window = series.filter { Day.diff($0.date, last.date) < 14 }
        guard window.count >= 7 else { return nil }
        let xs = window.map { Double(Day.diff(window[0].date, $0.date)) }, ys = window.map(\.trend)
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        var top = 0.0, bottom = 0.0
        for (x, y) in zip(xs, ys) { top += (x - mx) * (y - my); bottom += (x - mx) * (x - mx) }
        return bottom > 0 ? top / bottom * 7 : nil
    }

    static func estimate(_ trend: Double, _ pace: Double?, _ target: Double?, from: String) -> TargetEstimate {
        guard let target, target > 0 else { return .unknown }
        let gap = target - trend
        if abs(gap) < 0.2 { return .reached }
        guard let pace else { return .unknown }
        if (pace < 0) != (gap < 0) || abs(pace) < 0.05 { return .off }
        let weeks = abs(gap) / abs(pace)
        return weeks > 260 ? .off : .date(Day.add(from, Int(jsRound(weeks * 7))))
    }
}

// MARK: - Chytrý cíl

enum SmartGoal {
    static let minDays = 14, minWeighIns = 4
    static let minDifference = 75.0

    enum Estimate: Equatable {
        case learning(days: Int, weighIns: Int, needDays: Int, needWeighIns: Int)
        case ready(tdee: Double, avgIntake: Double, deltaKg: Double, days: Int, loggedDays: Int)
    }

    static func tdee(_ avg: Double, _ deltaKg: Double, _ days: Int) -> Double { avg - deltaKg * 7700 / Double(days) }

    static func estimate(totals: [String: DayTotal], weights: [WeightEntry], series: [TrendPoint], today: String) -> Estimate {
        let first = Day.add(today, -21), last = Day.add(today, -1)
        let logged = (0..<21).compactMap { totals[Day.add(first, $0)]?.kcal }
        let weighIns = weights.filter { $0.date >= first && $0.date <= last }.count
        let needDays = max(0, minDays - logged.count), needWeigh = max(0, minWeighIns - weighIns)
        let end = Trend.at(series, last)
        var startDate = Day.add(first, -1)
        var start = Trend.at(series, startDate)
        if start == nil, let p = series.first(where: { $0.date >= first }) { startDate = p.date; start = p.trend }
        let days = Day.diff(startDate, last)
        guard needDays == 0, needWeigh == 0, let end, let start, days >= 7 else {
            return .learning(days: logged.count, weighIns: weighIns, needDays: needDays,
                             needWeighIns: needWeigh > 0 ? needWeigh : (days < 7 && needDays == 0 ? 1 : 0))
        }
        let avg = logged.reduce(0, +) / Double(logged.count)
        return .ready(tdee: tdee(avg, end - start, days), avgIntake: avg, deltaKg: end - start, days: days, loggedDays: logged.count)
    }

    struct Pace: Equatable { var kgPerWeek: Double; var fromProfile: Bool; var capped: Bool }

    static func pace(_ profile: Profile?, trend: Double, today: String) -> Pace {
        guard let target = profile?.target_weight_kg, target > 0, let date = profile?.target_date, date > today else {
            return Pace(kgPerWeek: -0.5, fromProfile: false, capped: false)
        }
        let need = (target - trend) / max(1, Double(Day.diff(today, date)) / 7)
        let cap = trend * 0.01
        return abs(need) > cap ? Pace(kgPerWeek: need < 0 ? -cap : cap, fromProfile: true, capped: true)
            : Pace(kgPerWeek: need, fromProfile: true, capped: false)
    }

    static func recommend(_ tdee: Double, _ kgPerWeek: Double) -> Double { max(1200, jsRound((tdee + kgPerWeek * 7700 / 7) / 10) * 10) }
}

// MARK: - Review týdne

struct WeekReview {
    let monday: String
    let sunday: String
    var loggedDays = 0
    var avgKcal: Double?
    var avgGoal: Double?
    var proteinDays = 0
    var steps = 0
    var trendDelta: Double?
    var verdict = ""

    init(monday: String, totals: [String: DayTotal], activity: [String: DayActivity], base: Double, proteinGoal: Double, weight: Double?, series: [TrendPoint]) {
        self.monday = monday
        let days = Day.week(monday)
        sunday = days[6]
        var kcal = 0.0, goal = 0.0, overWeekend = 0.0, overWeekday = 0.0
        for (i, key) in days.enumerated() {
            steps += activity[key]?.steps ?? 0
            guard let total = totals[key] else { continue }
            let target = base + Activity.bonus(activity[key], weight)
            loggedDays += 1
            kcal += total.kcal
            goal += target
            if total.protein >= proteinGoal { proteinDays += 1 }
            let over = max(0, total.kcal - target)
            if i >= 5 { overWeekend += over } else { overWeekday += over }
        }
        let start = Trend.at(series, Day.add(monday, -1)) ?? series.first { $0.date >= monday }?.trend
        let end = Trend.at(series, sunday)
        if series.filter({ $0.weight != nil && $0.date <= sunday }).count >= 3, let start, let end { trendDelta = end - start }
        if loggedDays > 0 { avgKcal = kcal / Double(loggedDays); avgGoal = goal / Double(loggedDays) }
        verdict = pick(weekendHeavy: overWeekend > overWeekday)
    }

    private func pick(weekendHeavy: Bool) -> String {
        guard loggedDays >= 4, let avgKcal, let avgGoal else {
            return loggedDays == 0 ? "Nic zapsaného. Z prázdného týdne se nic nevyčte."
                : "Zapsané jen \(loggedDays) \(plural(loggedDays, "den", "dny", "dní")), z toho se nic nevyčte."
        }
        let over = avgKcal - avgGoal
        if over <= 50 {
            return proteinDays >= 5 ? "Týden v suchu. \(proteinDays)/7 dní bílkoviny. Klasika."
                : "Kalorie sedí, bílkoviny jen \(proteinDays)/7 dní. Tam je rezerva."
        }
        if let trendDelta, trendDelta < 0 {
            return weekendHeavy ? "Víkend ujel, trend stejně dolů. Pokračuj." : "Pár dní ujelo, trend stejně dolů. Pokračuj."
        }
        return "Zprasený o ~\(num(jsRound(over / 10) * 10, 0)) kcal denně. Tenhle týden se to srovná."
    }
}
