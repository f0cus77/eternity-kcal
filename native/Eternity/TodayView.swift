import SwiftUI

struct TodayView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppUI.self) private var ui

    private var isToday: Bool { ui.day == ui.today }

    var body: some View {
        let totals = store.totals
        let total = totals[ui.day] ?? DayTotal()
        let goal = store.kcalGoal(on: ui.day)
        NavigationStack {
            List {
                Section {
                    notices
                    hero(total, goal).listRowInsets(EdgeInsets())
                    VStack(spacing: 24) {
                        protein(total.protein)
                        DayStrip(totals: totals)
                        logButtons
                        activity
                        if isToday { week(store.budget(totals)) }
                    }
                    .padding(.bottom, 18)
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))

                mealsSection
                quickSection
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 10)
            .screenScroll(ui)
            .navigationTitle(isToday ? Day.title(ui.day, "EEEE d. M.") : Day.title(ui.day, "EEEE d. MMMM"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isToday {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Dnes") { ui.show(day: ui.today) }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Denní cíl", systemImage: "slider.horizontal.3") { ui.goals() }
                }
            }
        }
    }

    // MARK: Souhrn

    private func hero(_ total: DayTotal, _ goal: Double) -> some View {
        let left = goal - total.kcal
        return InfinityView(eaten: total.kcal / max(1, goal), opened: ui.ready, paused: ui.tab != .today || ui.covered)
            .overlay {
                GeometryReader { box in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(cz(abs(left)))
                            .font(.display(50, relativeTo: .largeTitle))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: left))
                            .animation(.snappy(duration: 0.4), value: left)
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                        Text(left >= 0 ? "kcal zbývá" : "kcal nad cíl")
                            .font(.headline)
                        Text("\(cz(total.kcal)) z \(cz(goal))")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(Color.muted)
                            .padding(.top, 8)
                    }
                    .foregroundStyle(Color.ink)
                    .frame(width: max(60, InfinityView.leading(box.size.width) - 40), alignment: .leading)
                    .frame(maxHeight: .infinity)
                    .padding(.leading, 20)
                }
                .allowsHitTesting(false)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(cz(abs(left))) \(left >= 0 ? "kcal zbývá" : "kcal nad cíl"), snědeno \(cz(total.kcal)) z \(cz(goal))")
    }

    private func protein(_ value: Double) -> some View {
        let goal = max(1, store.goals.protein)
        return VStack(spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text("Bílkoviny").font(.headline)
                Spacer()
                Text("\(Text(num(value, 0)).foregroundStyle(Color.ink).fontWeight(.semibold)) z \(num(goal, 0)) g")
                    .monospacedDigit()
                    .foregroundStyle(Color.muted)
                    .contentTransition(.numericText(value: value))
            }
            Bar(value: value / goal).frame(height: 8)
        }
        .foregroundStyle(Color.ink)
        .animation(.snappy, value: value)
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { ui.root?.dock?.eyeRect = $0 }
        .accessibilityElement(children: .combine)
    }

    // MARK: Zápis

    private var logButtons: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button { ui.compose("text") } label: {
                    Text("Zapsat jídlo").font(.headline).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Color.ground)
                        .frame(maxWidth: .infinity).frame(height: 38)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                round("Vyfotit jídlo", "camera") { ui.compose("camera") }
                round("Naskenovat čárový kód", "barcode.viewfinder") { ui.compose("scan") }
            }
        }
    }

    private func round(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3.weight(.medium)).frame(width: 38, height: 38)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(title)
    }

    // MARK: Aktivita a týden

    private var activity: some View {
        let day = store.activity(on: ui.day)
        let steps = Activity.steps(day.steps, store.weight)
        return GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                tile("Trénink", day.strength ? "+\(num(Activity.strength(store.weight), 0)) kcal" : "Bez tréninku", "dumbbell.fill", on: day.strength) {
                    Haptics.play(day.strength ? "light" : "success")
                    withAnimation(.snappy) { store.toggleStrength(ui.day) }
                }
                .accessibilityAddTraits(day.strength ? .isSelected : [])
                tile("Kroky", day.steps > 0 ? "\(num(Double(day.steps), 0)), +\(num(steps, 0)) kcal" : "Zapsat kroky", "figure.walk", on: false) { ui.steps() }
            }
        }
    }

    @ViewBuilder private func tile(_ title: String, _ sub: String, _ icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.body.weight(.semibold)).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(sub).font(.caption).monospacedDigit().opacity(0.7).lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(on ? Color.ground : Color.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonBorderShape(.roundedRectangle(radius: 22))
        if on { button.buttonStyle(.glassProminent) } else { button.buttonStyle(.glass) }
    }

    private func week(_ budget: WeekBudget) -> some View {
        Button {
            Haptics.play("light")
            ui.tab = .week
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(budget.remaining >= 0 ? "Tento týden zbývá \(num(budget.remaining, 0)) kcal" : "Tento týden \(num(-budget.remaining, 0)) kcal přes")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                    Text("Na dnešek vychází \(num(budget.recommended, 0)) kcal").font(.footnote).foregroundStyle(Color.muted)
                }
                .monospacedDigit()
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Upozornění

    @ViewBuilder private var notices: some View {
        if store.saveFailed {
            notice("Nepovedlo se uložit", "V telefonu asi došlo místo. Uvolni ho a zapiš jídlo znovu.", "exclamationmark.triangle")
        }
        if store.migration == .failed {
            notice("Stará data se nenačetla", "Nic se neztratilo. Zavři appku úplně a otevři ji znovu, zkusí to ještě jednou.", "arrow.clockwise")
        }
        let last = Day.add(Day.monday(ui.today), -7)
        if isToday, Day.weekday(ui.today) == 0, store.data.reviewSeen != Day.isoWeek(last), store.data.meals.contains(where: { $0.date >= last && $0.date < ui.today }) {
            Button { ui.tab = .week } label: { notice("Minulý týden je uzavřený", "Podívej se, jak dopadl.", "chevron.right") }.buttonStyle(.plain)
        }
    }

    private func notice(_ title: String, _ text: String, _ icon: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                Text(text).font(.footnote).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
            Image(systemName: icon).foregroundStyle(Color.muted)
        }
        .padding(14)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.vertical, 6)
    }

    // MARK: Seznamy

    @ViewBuilder private var mealsSection: some View {
        let meals = store.meals(on: ui.day)
        Section {
            if meals.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(isToday ? "Zatím nic zapsaného" : "Ten den nic").font(.display(24)).foregroundStyle(Color.ink)
                    Text("Napiš třeba „dvě vejce a rohlík“. Kalorie a bílkoviny se dopočítají.")
                        .font(.subheadline).foregroundStyle(Color.muted)
                }
                .padding(.vertical, 10)
                .listRowSeparator(.hidden)
            } else {
                ListTitle(text: isToday ? "Dnes" : "Zapsáno")
                ForEach(meals) { meal in MealLine(meal: meal) }
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
    }

    private var quickSection: some View {
        Section {
            ListTitle(text: "Rychle zapsat").padding(.top, 22)
            ForEach(Portion.quick(store.data.meals, store.data.customFoods)) { food in
                let total = food.macros(food.defaultAmount)
                HStack(spacing: 8) {
                    Button { ui.amount(food) } label: {
                        FoodLine(protein: total.protein, title: food.name, subtitle: "\(food.label(food.defaultAmount)), \(num(total.kcal, 0)) kcal")
                    }
                    .buttonStyle(.borderless)
                    Button { ui.log(food, food.defaultAmount) } label: {
                        Image(systemName: "plus").font(.body.weight(.semibold)).frame(width: 26, height: 26)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Zapsat \(food.name)")
                }
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button("Zapsat", systemImage: "plus") { ui.log(food, food.defaultAmount) }.tint(Color(hex: 0x3a3a42))
                }
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
    }
}

// MARK: - Společné kousky

struct Bar: View {
    let value: Double

    var body: some View {
        GeometryReader { box in
            Capsule().fill(Color.track)
                .overlay(alignment: .leading) {
                    let width = box.size.width * min(1, max(0, value))
                    Capsule().fill(Color.ink).frame(width: value > 0 ? max(box.size.height, width) : 0)
                }
        }
        .accessibilityHidden(true)
    }
}

struct ListTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.display(22)).foregroundStyle(Color.ink)
            .padding(.vertical, 6)
            .listRowSeparator(.hidden)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Řádek jídla: bílkoviny vlevo, název a porce uprostřed.
struct FoodLine: View {
    let protein: Double
    let title: String
    let subtitle: String
    var trailing: String?

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(num(protein, protein >= 100 ? 0 : 1)).font(.display(15)).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
                Text("g").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.muted)
            }
            .frame(width: 46, height: 46)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .dynamicTypeSize(...DynamicTypeSize.large)
            .accessibilityLabel("\(num(protein)) gramů bílkovin")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(1)
                Text(subtitle).font(.footnote).foregroundStyle(Color.muted).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 4)
            if let trailing { Text(trailing).font(.footnote).foregroundStyle(Color.muted).monospacedDigit() }
        }
        .foregroundStyle(Color.ink)
        .frame(minHeight: 66)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct MealLine: View {
    let meal: Meal
    @Environment(AppUI.self) private var ui

    private var amount: String {
        var parts: [String] = []
        if meal.grams > 0 { parts.append("\(num(meal.grams, 0)) g") }
        if meal.ml > 0 { parts.append("\(num(meal.ml, 0)) ml") }
        parts.append("\(num(meal.total.kcal, 0)) kcal")
        return parts.joined(separator: ", ")
    }

    var body: some View {
        Button { ui.open(meal) } label: {
            FoodLine(protein: meal.total.protein, title: meal.name, subtitle: amount, trailing: Day.text(meal.time, "H:mm"))
        }
        .buttonStyle(.borderless)
        .listRowSeparatorTint(Color.line)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button("Smazat", systemImage: "trash", role: .destructive) { ui.delete(meal) }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button("Znovu", systemImage: "arrow.clockwise") { ui.again(meal) }.tint(Color(hex: 0x3a3a42))
            Button("Uložit", systemImage: "bookmark") { ui.keep(name: meal.name, items: meal.items) }.tint(Color(hex: 0x26262c))
        }
        .contextMenu {
            Button("Upravit", systemImage: "pencil") { ui.open(meal) }
            Button("Zapsat znovu", systemImage: "arrow.clockwise") { ui.again(meal) }
            Button("Uložit do Jídel", systemImage: "bookmark") { ui.keep(name: meal.name, items: meal.items) }
            Divider()
            Button("Smazat", systemImage: "trash", role: .destructive) { ui.delete(meal) }
        }
    }
}

/// Sedm dní vybraného týdne. Sloupek se plní podle cíle toho dne.
struct DayStrip: View {
    let totals: [String: DayTotal]
    @Environment(AppStore.self) private var store
    @Environment(AppUI.self) private var ui

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Day.week(Day.monday(ui.day)), id: \.self) { key in item(key) }
        }
    }

    private func item(_ key: String) -> some View {
        let selected = key == ui.day, future = key > ui.today
        let kcal = totals[key]?.kcal ?? 0
        return Button {
            Haptics.play("selection")
            withAnimation(.snappy(duration: 0.25)) { ui.day = key }
        } label: {
            VStack(spacing: 8) {
                Pill(value: kcal / max(1, store.kcalGoal(on: key))).frame(width: 14, height: 34)
                Text(Day.labels[Day.weekday(key)])
                    .font(.footnote.weight(selected ? .bold : .regular))
                    .foregroundStyle(selected ? Color.ink : Color.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background { if selected { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.surface) } }
            .contentShape(Rectangle())
            .opacity(future ? 0.4 : 1)
        }
        .buttonStyle(.borderless)
        .disabled(future)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel("\(Day.title(key, "EEEE d. MMMM")), \(num(kcal, 0)) kcal")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Svislý sloupek plněný odspodu.
struct Pill: View {
    let value: Double

    var body: some View {
        GeometryReader { box in
            Capsule().fill(Color.track)
                .overlay(alignment: .bottom) {
                    Capsule().fill(Color.ink)
                        .frame(height: value > 0 ? max(box.size.width, box.size.height * min(1, value)) : 0)
                }
        }
        .animation(.snappy, value: value)
    }
}
