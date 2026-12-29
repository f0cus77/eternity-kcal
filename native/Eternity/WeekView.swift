import SwiftUI

struct WeekView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppUI.self) private var ui
    @State private var selected: String?
    @State private var month: String?

    var body: some View {
        let totals = store.totals
        let budget = store.budget(totals)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeader(title: "Týden") {}
                    VStack(alignment: .leading, spacing: 40) {
                        summary(budget)
                        reviews(totals, budget)
                        calendar(totals)
                    }
                    .padding(.top, 16)
                }
                .padding(.horizontal, 20)
            }
            .screenScroll(ui)
            .onAppear { store.seeReview(Day.isoWeek(Day.add(budget.monday, -7))) }
        }
    }

    // MARK: Rozpočet

    private func summary(_ b: WeekBudget) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            BigNumber(value: abs(b.remaining), unit: "kcal")
            Text(b.remaining >= 0 ? "zbývá na tento týden" : "nad rozpočet týdne").font(.headline)
            Text(advice(b)).font(.subheadline).foregroundStyle(Color.muted).monospacedDigit().padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)
            chart(b).padding(.top, 26)
            Text(detail(b)).font(.subheadline).monospacedDigit().foregroundStyle(Color.muted).padding(.top, 14)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .foregroundStyle(Color.ink)
    }

    private func advice(_ b: WeekBudget) -> String {
        if b.floored { return "Drž aspoň \(num(b.recommended, 0)) kcal denně. Nehladověj kvůli jednomu dni, zbytek se rozloží i do dalšího týdne." }
        let more = b.daysLeft - 1
        return "Dnes vychází \(num(b.recommended, 0)) kcal" + (more > 0 ? " a stejně tak \(more) \(plural(more, "další den", "další dny", "dalších dní"))." : ".")
    }

    private func detail(_ b: WeekBudget) -> String {
        guard let day = b.days.first(where: { $0.key == selected ?? ui.today }) else { return "" }
        let name = "\(day.label) \(Day.short(day.key)): "
        switch day.status {
        case .future: return name + "doporučeno \(num(b.recommended, 0)) kcal"
        case .unlogged: return name + "nezapsáno, do rozpočtu se nepočítá"
        default: return name + "\(num(day.eaten, 0)) z \(num(day.goal, 0)) kcal, \(num(day.protein, 0)) g bílkovin"
        }
    }

    /// Sedm sloupků na společném měřítku; čárka je cíl toho dne.
    private func chart(_ b: WeekBudget) -> some View {
        let top = max(1, b.days.map { max($0.eaten, $0.goal) }.max() ?? 1)
        let height: CGFloat = 132
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(b.days) { day in
                let on = day.key == selected ?? ui.today
                Button {
                    Haptics.play("selection")
                    withAnimation(.snappy(duration: 0.2)) { selected = day.key }
                } label: {
                    VStack(spacing: 10) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(day.status == .unlogged ? Color.clear : Color.track)
                                .strokeBorder(Color.line, style: StrokeStyle(lineWidth: 1, dash: day.status == .unlogged ? [3, 4] : []))
                                .frame(height: height * day.goal / top)
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(on ? Color.ink : Color.muted)
                                .frame(height: height * day.eaten / top)
                            if day.eaten > 0 {
                                Rectangle().fill(day.eaten > day.goal ? Color.ground : Color.muted)
                                    .frame(height: 2).offset(y: -height * day.goal / top)
                            }
                        }
                        .frame(height: height, alignment: .bottom)
                        Text(day.label).font(.footnote.weight(on ? .bold : .regular)).foregroundStyle(on ? Color.ink : Color.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(Day.title(day.key, "EEEE")), \(num(day.eaten, 0)) z \(num(day.goal, 0)) kcal")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: Ohlédnutí

    @ViewBuilder private func reviews(_ totals: [String: DayTotal], _ b: WeekBudget) -> some View {
        let hour = Day.calendar.component(.hour, from: AppClock.now)
        if Day.weekday(ui.today) == 6 && hour >= 18 { review("Tento týden zatím", b.monday, totals) }
        if store.data.meals.contains(where: { $0.date < b.monday }) { review("Minulý týden", Day.add(b.monday, -7), totals) }
    }

    private func review(_ title: String, _ monday: String, _ totals: [String: DayTotal]) -> some View {
        let r = WeekReview(monday: monday, totals: totals, activity: store.data.activity, base: store.goals.kcal,
                           proteinGoal: store.goals.protein, weight: store.weight, series: store.series)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.display(22)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(Day.short(r.monday)) – \(Day.short(r.sunday))").font(.footnote).foregroundStyle(Color.muted).monospacedDigit()
            }
            Text(r.verdict).font(.body).fixedSize(horizontal: false, vertical: true)
            if r.loggedDays > 0 {
                VStack(spacing: 0) {
                    fact("Průměr za den", "\(num(r.avgKcal ?? 0, 0)) z \(num(r.avgGoal ?? 0, 0)) kcal")
                    fact("Splněné bílkoviny", "\(r.proteinDays) ze 7 dní")
                    fact("Trend váhy", r.trendDelta.map { "\(delta($0)) kg" } ?? "zatím není")
                    fact("Zapsáno", "\(r.loggedDays) ze 7 dní")
                    if r.steps > 0 { fact("Kroky", num(Double(r.steps), 0)) }
                }
            }
        }
        .foregroundStyle(Color.ink)
    }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(Color.muted)
            Spacer()
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .font(.subheadline)
        .padding(.vertical, 11)
        .overlay(alignment: .top) { Rectangle().fill(Color.line).frame(height: 0.5) }
        .accessibilityElement(children: .combine)
    }

    // MARK: Kalendář

    private func calendar(_ totals: [String: DayTotal]) -> some View {
        let first = month ?? String(ui.today.prefix(7)) + "-01"
        let count = Day.calendar.range(of: .day, in: .month, for: Day.parse(first))?.count ?? 30
        let current = ui.today.hasPrefix(first.prefix(7))
        func move(_ by: Int) {
            guard let next = Day.calendar.date(byAdding: .month, value: by, to: Day.parse(first)) else { return }
            Haptics.play("selection")
            withAnimation(.snappy(duration: 0.2)) { month = Day.key(next) }
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(Day.title(first, "LLLL yyyy")).font(.display(22)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Předchozí měsíc", systemImage: "chevron.left") { move(-1) }
                Button("Další měsíc", systemImage: "chevron.right") { move(1) }.disabled(current)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(Day.labels, id: \.self) { Text($0).font(.caption).foregroundStyle(Color.muted).padding(.bottom, 4) }
                ForEach(0..<Day.weekday(first), id: \.self) { _ in Color.clear.frame(height: 48) }
                ForEach(0..<count, id: \.self) { i in cell(Day.add(first, i), i + 1, totals) }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            Text("Čárka pod dnem ukazuje, kolik z cíle jsi snědl. Klepnutím den otevřeš.").font(.footnote).foregroundStyle(Color.muted)
        }
        .foregroundStyle(Color.ink)
    }

    private func cell(_ key: String, _ number: Int, _ totals: [String: DayTotal]) -> some View {
        let total = totals[key], today = key == ui.today
        return Button {
            Haptics.play("light")
            ui.show(day: key)
        } label: {
            VStack(spacing: 7) {
                Text("\(number)").font(.callout.weight(today ? .bold : .regular)).monospacedDigit()
                    .foregroundStyle(total == nil && !today ? Color.muted : Color.ink)
                Bar(value: (total?.kcal ?? 0) / max(1, store.kcalGoal(on: key))).frame(width: 22, height: 4).opacity(total == nil ? 0 : 1)
            }
            .frame(maxWidth: .infinity).frame(height: 48)
            .background { if today { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.surface) } }
            .contentShape(Rectangle())
            .opacity(key > ui.today ? 0.35 : 1)
        }
        .buttonStyle(.plain)
        .disabled(key > ui.today)
        .accessibilityLabel("\(Day.long(key)), \(total.map { "\(num($0.kcal, 0)) kcal" } ?? "nic")")
    }
}

struct BigNumber: View {
    let value: Double
    let unit: String
    var digits = 0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(cz(value, digits)).font(.display(60, relativeTo: .largeTitle)).monospacedDigit()
                .contentTransition(.numericText(value: value)).animation(.snappy, value: value)
            Text(unit).font(.display(22)).foregroundStyle(Color.muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .foregroundStyle(Color.ink)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .combine)
    }
}
