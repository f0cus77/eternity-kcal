import SwiftUI
import Charts

struct WeightView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppUI.self) private var ui
    @State private var picked: Date?

    var body: some View {
        let series = store.series
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeader(title: "Váha") {}
                    VStack(alignment: .leading, spacing: 40) {
                        VStack(alignment: .leading, spacing: 22) {
                            if store.data.weights.isEmpty { empty } else { trend(series) }
                            Button { ui.weigh() } label: {
                                Text("Zapsat váhu").font(.headline).foregroundStyle(Color.ground).frame(maxWidth: .infinity).frame(height: 38)
                            }
                            .buttonStyle(.glassProminent)
                            .buttonBorderShape(.capsule)
                        }
                        smart(series)
                        goals
                    }
                    .padding(.top, 16)
                }
                .padding(.horizontal, 20)
            }
            .screenScroll(ui)
        }
        .foregroundStyle(Color.ink)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Ještě žádné vážení").font(.display(28))
            Text("Zvaž se ráno po probuzení. Trend uvidíš od třetího vážení.").font(.subheadline).foregroundStyle(Color.muted)
        }
        .padding(.top, 12)
    }

    // MARK: Trend

    private func trend(_ series: [TrendPoint]) -> some View {
        let weights = store.data.weights, ready = weights.count >= 3
        let last = series.last?.trend ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            BigNumber(value: ready ? last : weights.last?.weight_kg ?? 0, unit: "kg", digits: 1)
            Text(ready ? "trend váhy" : "poslední vážení").font(.headline)
            Text(sentence(series, ready)).font(.subheadline).foregroundStyle(Color.muted).padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)
            if weights.count > 1 { chart(series, ready).padding(.top, 24) }
        }
        .monospacedDigit()
    }

    private func sentence(_ series: [TrendPoint], _ ready: Bool) -> String {
        guard ready, let last = series.last else {
            return "Trend od třetího vážení, \(store.data.weights.count == 1 ? "ještě dvě" : "ještě jedno")."
        }
        guard let pace = Trend.pace(series) else { return "Tempo ukážu po týdnu vážení." }
        let start = "\(delta(pace)) kg týdně"
        guard let target = store.data.profile?.target_weight_kg, target > 0 else { return start + "." }
        switch Trend.estimate(last.trend, pace, target, from: last.date) {
        case .date(let day): return "\(start). Cíl \(cz(target, 1)) kg vychází kolem \(Day.long(day)) (odhad)."
        case .reached: return "\(start). Cíl \(cz(target, 1)) kg je tady."
        case .off: return "\(start). Tímhle tempem cíl \(cz(target, 1)) kg nevychází."
        case .unknown: return start + "."
        }
    }

    private func chart(_ series: [TrendPoint], _ ready: Bool) -> some View {
        let from = Day.add(series.last?.date ?? ui.today, -29)
        let shown = series.filter { $0.date >= from }
        let values = shown.map(\.trend) + shown.compactMap(\.weight)
        let low = values.min() ?? 0, high = values.max() ?? 1
        let target = store.data.profile?.target_weight_kg.flatMap { $0 > low - 3 && $0 < high + 3 ? $0 : nil }
        let domain = (min(low, target ?? low) - 0.5)...(max(high, target ?? high) + 0.5)
        let point = picked.flatMap { date in shown.last { $0.date <= Day.key(date) } ?? shown.first }
        return VStack(alignment: .leading, spacing: 10) {
            Group {
                if let point {
                    Text("\(Day.short(point.date)): trend \(cz(point.trend, 1)) kg" + (point.weight.map { ", vážení \(cz($0, 1)) kg" } ?? ""))
                } else {
                    Text(ready ? "Čára je trend, tečky jednotlivá vážení" : "Tečky jsou jednotlivá vážení")
                }
            }
            .font(.footnote).foregroundStyle(Color.muted)
            Chart {
                if let target {
                    RuleMark(y: .value("Cíl", target)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(Color.muted)
                        .annotation(position: .top, alignment: .leading, spacing: 2) { Text("Cíl \(cz(target, 1))").font(.caption2).foregroundStyle(Color.muted) }
                }
                ForEach(shown) { p in
                    if let weight = p.weight {
                        PointMark(x: .value("Den", Day.parse(p.date)), y: .value("Vážení", weight)).symbolSize(26).foregroundStyle(Color.muted)
                    }
                }
                if ready {
                    ForEach(shown) { p in
                        LineMark(x: .value("Den", Day.parse(p.date)), y: .value("Trend", p.trend))
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)).foregroundStyle(Color.ink)
                    }
                }
                if let point {
                    RuleMark(x: .value("Den", Day.parse(point.date))).lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(Color.line)
                    PointMark(x: .value("Den", Day.parse(point.date)), y: .value("Trend", point.trend)).symbolSize(80).foregroundStyle(Color.ink)
                }
            }
            .chartYScale(domain: domain)
            .chartXSelection(value: $picked)
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Color.line); AxisValueLabel().foregroundStyle(Color.muted) } }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisValueLabel(anchor: .top, collisionResolution: .greedy) { if let date = value.as(Date.self) { Text(Day.text(date, "d. M.")).fixedSize().foregroundStyle(Color.muted) } }
                }
            }
            .frame(height: 210)
        }
        .sensoryFeedback(.selection, trigger: point?.date)
    }

    // MARK: Chytrý cíl

    private func smart(_ series: [TrendPoint]) -> some View {
        let estimate = SmartGoal.estimate(totals: store.totals, weights: store.data.weights, series: series, today: ui.today)
        let pace = SmartGoal.pace(store.data.profile, trend: series.last?.trend ?? store.weight ?? 0, today: ui.today)
        let keep = abs(pace.kgPerWeek) < 0.05
        return VStack(alignment: .leading, spacing: 12) {
            Text("Chytrý cíl").font(.display(22)).accessibilityAddTraits(.isHeader)
            switch estimate {
            case .learning(let days, let weighIns, let needDays, let needWeighIns):
                Text("Spočítá ti cíl z toho, co jíš a jak se hýbe váha. Ještě potřebuje \(needs(needDays, needWeighIns)).")
                    .font(.subheadline).foregroundStyle(Color.muted)
                learning("Zapsané dny", days, SmartGoal.minDays)
                learning("Vážení", weighIns, SmartGoal.minWeighIns)
            case .ready(let tdee, let average, let change, _, let logged):
                let goal = SmartGoal.recommend(tdee, pace.kgPerWeek)
                let aim = keep ? "Na udržení" : "Na \(delta(pace.kgPerWeek)) kg týdně"
                let burn = num(jsRound(tdee / 10) * 10, 0)
                if abs(goal - store.goals.kcal) >= SmartGoal.minDifference {
                    Text("Váhu držíš při ~\(burn) kcal. \(aim) nastav \(num(goal, 0)) kcal.").font(.body)
                    Text("Odhad z \(logged) zapsaných dní: průměr \(num(jsRound(average / 10) * 10, 0)) kcal, trend \(delta(change)) kg. \(source(pace))")
                        .font(.footnote).foregroundStyle(Color.muted)
                    Button { apply(goal) } label: {
                        Text("Použít \(num(goal, 0)) kcal").font(.headline).frame(maxWidth: .infinity).frame(height: 34)
                    }
                    .buttonStyle(.glass).buttonBorderShape(.capsule)
                } else {
                    Text("Váhu držíš při ~\(burn) kcal (odhad). \(aim) ti cíl \(num(store.goals.kcal, 0)) kcal sedí.").font(.body)
                }
            }
        }
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
    }

    private func needs(_ days: Int, _ weighIns: Int) -> String {
        var parts: [String] = []
        if days > 0 { parts.append("\(days) \(plural(days, "den", "dny", "dní")) zápisů") }
        if weighIns > 0 { parts.append("\(weighIns) vážení") }
        return parts.joined(separator: " a ")
    }

    private func source(_ pace: SmartGoal.Pace) -> String {
        guard pace.fromProfile else { return "Bez cílové váhy počítám s −0,5 kg týdně." }
        return pace.capped ? "Tempo je omezené na 1 % váhy týdně." : "Tempo je podle tvojí cílové váhy."
    }

    private func learning(_ name: String, _ have: Int, _ need: Int) -> some View {
        HStack(spacing: 12) {
            Text(name).font(.footnote).foregroundStyle(Color.muted).frame(width: 96, alignment: .leading)
            Bar(value: Double(have) / Double(need)).frame(height: 6)
            Text("\(min(have, need)) z \(need)").font(.footnote).foregroundStyle(Color.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private func apply(_ kcal: Double) {
        let old = store.goals
        Haptics.play("success")
        withAnimation(.snappy) { store.setGoals(kcal: kcal, protein: old.protein) }
        ui.say("Denní cíl \(num(kcal, 0)) kcal") { store.setGoals(kcal: old.kcal, protein: old.protein) }
    }

    private var goals: some View {
        Button { ui.goals() } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Denní cíl").font(.headline)
                    Text("\(num(store.goals.kcal, 0)) kcal, \(num(store.goals.protein, 0)) g bílkovin" + (store.data.profile?.target_weight_kg.map { ", váha \(cz($0, 1)) kg" } ?? ""))
                        .font(.subheadline).foregroundStyle(Color.muted).monospacedDigit()
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted)
            }
            .padding(16)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
