import SwiftUI

struct FoodsView: View {
    @Environment(AppStore.self) private var store
    @Environment(AppUI.self) private var ui
    @State private var search = ""
    @State private var renaming: CustomFood?
    @State private var name = ""

    private var foods: [CustomFood] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? store.data.customFoods : store.data.customFoods.filter { $0.name.localizedStandardContains(q) }
    }

    var body: some View {
        NavigationStack {
            list
            .alert("Přejmenovat jídlo", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Název", text: $name)
                Button("Uložit") {
                    let text = name.trimmingCharacters(in: .whitespaces)
                    if let food = renaming, !text.isEmpty { store.rename(food.id, text) }
                    renaming = nil
                }
                Button("Zrušit", role: .cancel) { renaming = nil }
            }
        }
    }

    private var list: some View {
        List {
            Section {
                ScreenHeader(title: "Jídla") {
                    HeaderButton(title: "Nové jídlo", icon: "plus") { ui.newFood() }
                }
                // hledání až když je v čem hledat
                if store.data.customFoods.count > 5 {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
                        TextField("Hledat jídlo", text: $search).submitLabel(.search).autocorrectionDisabled()
                        if !search.isEmpty {
                            Button("Smazat hledání", systemImage: "xmark.circle.fill") { search = "" }
                                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(Color.muted)
                        }
                    }
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Color.surface, in: .capsule)
                    .padding(.vertical, 8)
                }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            ForEach(foods) { food in
                let portion = Portion(food: food)
                Button { ui.amount(portion) } label: {
                    FoodLine(protein: food.macrosPerServing.protein, title: portion.name, subtitle: subtitle(portion))
                }
                .buttonStyle(.borderless)
                .swipeActions(edge: .trailing) {
                    if food.locked != true { Button("Smazat", systemImage: "trash", role: .destructive) { delete(food) } }
                }
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button("Zapsat", systemImage: "plus") { ui.log(portion, portion.defaultAmount) }.tint(Color(hex: 0x3a3a42))
                }
                .contextMenu {
                    Button("Zapsat", systemImage: "plus") { ui.log(portion, portion.defaultAmount) }
                    if food.locked != true {
                        Button("Přejmenovat", systemImage: "pencil") { name = food.name; renaming = food }
                        Divider()
                        Button("Smazat", systemImage: "trash", role: .destructive) { delete(food) }
                    }
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(Color.line)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            if foods.isEmpty {
                Text("„\(search)“ tu nemáš. Přidej ho tlačítkem plus.").font(.subheadline).foregroundStyle(Color.muted)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20))
            } else if !store.data.customFoods.contains(where: { $0.locked != true }) {
                Text("Tvoje jídla přidáš tlačítkem plus, nebo je uložíš ze zapsaného jídla.").font(.footnote).foregroundStyle(Color.muted)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 16, leading: 20, bottom: 16, trailing: 20))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .screenScroll(ui)
    }

    private func subtitle(_ p: Portion) -> String {
        let base = p.unit == .grams ? "na \(num(p.baseGrams, 0)) g" : p.pieces ? "na kus" : "na porci"
        return "\(num(p.per.kcal, 0)) kcal \(base)"
    }

    private func delete(_ food: CustomFood) {
        Haptics.play("medium")
        withAnimation(.snappy) { store.removeFood(food.id) }
        ui.say("Smazáno: \(displayFoodName(food.name))") { store.add(food) }
    }
}
