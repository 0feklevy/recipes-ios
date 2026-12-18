import SwiftUI

enum GrocerySort: String, CaseIterable { case aisle, recipe, alpha
    var label: String { switch self { case .aisle: String(localized: "לפי מחלקה"); case .recipe: String(localized: "לפי מתכון"); case .alpha: String(localized: "א–ת") } }
}

struct GroceryView: View {
    @Environment(Store.self) private var store
    @State private var sort: GrocerySort = .aisle
    @State private var collapsed = Set<String>()
    @State private var showCompleted = false
    @State private var newItem = ""
    @State private var editing = false
    @State private var recipesOpen = true
    @State private var confirmClear = false
    @FocusState private var adding: Bool

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if !store.lib.groceryRecipeIDs.isEmpty { recipesStrip }
                    let open = store.lib.grocery.filter { !$0.checked }
                    if store.lib.grocery.isEmpty {
                        empty
                    } else {
                        ForEach(groups(open), id: \.0) { key, title, items in
                            groupCard(key: key, title: title, items: items)
                        }
                        addRow
                        let done = store.lib.grocery.filter(\.checked)
                        if !done.isEmpty { completedCard(done) }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 120)
            }
            .background(Color.white)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { RecipeDetailView(recipeID: $0) }
            .alert("לנקות את כל הרשימה?", isPresented: $confirmClear) {
                Button("ניקוי", role: .destructive) { store.lib.grocery = []; store.lib.groceryRecipeIDs = []; store.save() }
                Button("ביטול", role: .cancel) {}
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("רשימת קניות").font(.app(26, .bold))
                Spacer()
                Menu {
                    ShareLink(item: shareText) { Label("שיתוף הרשימה", systemImage: "square.and.arrow.up") }
                    Button { store.lib.grocery.removeAll(where: \.checked); store.save() } label: { Label("מחיקת פריטים שסומנו", systemImage: "checkmark.circle") }
                    Button(role: .destructive) { confirmClear = true } label: { Label("ניקוי כל הרשימה", systemImage: "trash") }
                } label: { CircleIcon(system: "ellipsis") }
            }
            .padding(.top, 8)
            HStack {
                Menu {
                    Picker("מיון", selection: $sort) { ForEach(GrocerySort.allCases, id: \.self) { Text($0.label).tag($0) } }
                } label: {
                    HStack(spacing: 6) { Image(systemName: "arrow.up.arrow.down"); Text(sort.label) }
                        .font(.app(14, .medium)).foregroundStyle(Color.ink2)
                }
                Spacer()
                if !store.lib.grocery.isEmpty {
                    Button { withAnimation { editing.toggle() } } label: { editing ? Text("סיום") : Text("עריכה") }.font(.app(15, .semibold)).foregroundStyle(Color.brand)
                }
            }
            Divider().overlay(Color.hairline)
        }
    }

    private var recipesStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation { recipesOpen.toggle() } } label: {
                HStack(spacing: 6) {
                    Text("מתכונים").font(.app(17, .semibold)).foregroundStyle(Color.ink)
                    Image(systemName: recipesOpen ? "chevron.down" : "chevron.forward").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink)
                }
            }
            if recipesOpen {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(store.lib.groceryRecipeIDs.compactMap(store.recipe)) { r in
                            NavigationLink(value: r.id) {
                                VStack(alignment: .leading, spacing: 6) {
                                    StoredImage(name: r.image, maxPixel: 300).frame(width: 100, height: 100).clipShape(RoundedRectangle(cornerRadius: 14))
                                    Text(r.title).font(.app(12, .medium)).foregroundStyle(Color.ink).lineLimit(2).frame(width: 100, alignment: .leading).multilineTextAlignment(.leading)
                                }
                            }
                            .buttonStyle(.plain)
                            .overlay(alignment: .topTrailing) {
                                if editing {
                                    Button { removeRecipe(r.id) } label: { Image(systemName: "minus.circle.fill").font(.system(size: 22)).foregroundStyle(.white, Color.brand) }.offset(x: 6, y: -6)
                                }
                            }
                        }
                    }
                    .padding(.top, 6)
                }
                .scrollClipDisabled()
            }
        }
    }

    private func groups(_ items: [GroceryItem]) -> [(String, String, [GroceryItem])] {
        switch sort {
        case .aisle:
            let d = Dictionary(grouping: items, by: \.aisle)
            return Aisle.order.compactMap { k in d[k].map { (k, Aisle.name(k), merge($0)) } }
        case .recipe:
            let d = Dictionary(grouping: items, by: { $0.recipeID ?? "" })
            return d.keys.sorted().map { k in (k, store.recipe(k)?.title ?? String(localized: "פריטים נוספים"), d[k]!) }
        case .alpha:
            return [("all", String(localized: "כל הפריטים"), items.sorted { $0.name.localizedCompare($1.name) == .orderedAscending })]
        }
    }

    /// Same ingredient from several recipes is shown once, with "מ-2 מתכונים".
    private func merge(_ items: [GroceryItem]) -> [GroceryItem] {
        items.sorted { ($0.ingredientID ?? $0.name) < ($1.ingredientID ?? $1.name) }
    }

    private func groupCard(key: String, title: String, items: [GroceryItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { if collapsed.contains(key) { collapsed.remove(key) } else { collapsed.insert(key) } } } label: {
                HStack {
                    Text(title).font(.app(16, .semibold)).foregroundStyle(Color.ink)
                    Text("(\(items.count))").font(.app(16)).foregroundStyle(Color.ink3)
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.ink)
                        .rotationEffect(.degrees(collapsed.contains(key) ? 90 : 0))
                }
                .padding(.vertical, 14)
            }
            if !collapsed.contains(key) {
                ForEach(items) { item in
                    Divider().overlay(Color.hairline)
                    GroceryRow(item: item, editing: editing, sameAs: store.lib.grocery.filter { $0.ingredientID != nil && $0.ingredientID == item.ingredientID && !$0.checked }.count)
                }
            }
        }
        .padding(.horizontal, 16).card(radius: 18)
    }

    private func completedCard(_ done: [GroceryItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { showCompleted.toggle() } } label: {
                HStack {
                    Text("נקנו").font(.app(16, .semibold)).foregroundStyle(Color.ink)
                    Text("\(done.count)").font(.app(16, .semibold)).foregroundStyle(Color.brand)
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.ink).rotationEffect(.degrees(showCompleted ? 0 : 90))
                }
                .padding(.vertical, 14)
            }
            if showCompleted {
                ForEach(done) { item in Divider().overlay(Color.hairline); GroceryRow(item: item, editing: editing, sameAs: 1) }
            }
        }
        .padding(.horizontal, 16).card(radius: 18)
    }

    private var addRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.ink2)
            TextField("הוספת פריט", text: $newItem).font(.app(15)).focused($adding).submitLabel(.done).onSubmit(add)
            if !newItem.isEmpty {
                Button(action: add) { Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)).foregroundStyle(.white).frame(width: 32, height: 32).background(Circle().fill(Color.brand)) }
            }
        }
        .padding(.horizontal, 16).frame(height: 52).background(RoundedRectangle(cornerRadius: 16).fill(Color.field))
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Image(systemName: "cart").font(.system(size: 30, weight: .light)).foregroundStyle(Color.brand)
                .frame(width: 72, height: 72).background(Circle().fill(Color.tint))
            Text("הרשימה ריקה").font(.app(18, .semibold))
            Text("פתחו מתכון ולחצו \"לקניות\", או הוסיפו פריט כאן.").font(.app(15)).foregroundStyle(Color.ink2).multilineTextAlignment(.center)
            addRow
        }
        .frame(maxWidth: .infinity).padding(.top, 60)
    }

    private func add() {
        let t = newItem.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        store.lib.grocery.append(Store.groceryItem(t, recipeID: nil))
        store.save(); store.showToast("\(t) נוסף"); newItem = ""
    }

    private func removeRecipe(_ id: String) {
        store.lib.groceryRecipeIDs.removeAll { $0 == id }
        store.lib.grocery.removeAll { $0.recipeID == id }
        store.save()
    }

    private var shareText: String {
        let open = store.lib.grocery.filter { !$0.checked }
        return String(localized: "רשימת קניות") + "\n\n" + groups(open).map { _, t, items in "\(t):\n" + items.map { "▢ \($0.text)" }.joined(separator: "\n") }.joined(separator: "\n\n")
    }
}

struct GroceryRow: View {
    @Environment(Store.self) private var store
    var item: GroceryItem
    var editing: Bool
    var sameAs: Int
    var body: some View {
        HStack(spacing: 12) {
            Button {
                if let i = store.lib.grocery.firstIndex(where: { $0.id == item.id }) {
                    withAnimation(.snappy) { store.lib.grocery[i].checked.toggle() }; store.save(); Haptic.tap()
                }
            } label: {
                RoundedRectangle(cornerRadius: 5).fill(item.checked ? Color.dark : .white)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(item.checked ? Color.dark : Color(hex: 0xCFCFD4), lineWidth: 1.5))
                    .overlay { if item.checked { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white) } }
                    .frame(width: 22, height: 22)
            }
            IngredientThumb(item: item.ingredientID.flatMap { Catalog.shared.byID[$0] }, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                (Text(item.quantity.map { qtyIso($0) + " " } ?? "").font(.app(15, .semibold)) + Text(item.name).font(.app(15)))
                    .foregroundStyle(item.checked ? Color.ink3 : Color.ink).strikethrough(item.checked)
                if let r = item.recipeID.flatMap(store.recipe), sameAs <= 1 {
                    Text(r.title).font(.app(12)).foregroundStyle(Color.ink3).lineLimit(1)
                } else if sameAs > 1 {
                    Text("מ־\(sameAs) מתכונים").font(.app(12)).foregroundStyle(Color.brand)
                }
            }
            Spacer()
            if editing {
                Button { store.lib.grocery.removeAll { $0.id == item.id }; store.save() } label: {
                    Image(systemName: "trash").font(.system(size: 14)).foregroundStyle(Color.brand)
                }
            }
        }
        .padding(.vertical, 10)
    }
}

/// "Add N items" checklist (Osta's add-to-grocery flow).
struct AddToGrocerySheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var recipe: Recipe
    var factor: Double
    @State private var selected = Set<Int>()
    @State private var mult: Double = 1
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        StoredImage(name: recipe.image, maxPixel: 200).frame(width: 56, height: 56).clipShape(Circle())
                        Text(recipe.title).font(.app(17, .semibold)).lineLimit(2)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text("כמויות"); Spacer(); Text("×" + Quantity.format(mult, fractions: true)).foregroundStyle(Color.ink2) }.font(.app(15, .medium))
                        Slider(value: $mult, in: 0.5...4, step: 0.5).tint(.brand)
                    }
                    .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(Color.tint))
                    HStack {
                        Text("מרכיבים").font(.app(17, .semibold))
                        Spacer()
                        Button {
                            selected = selected.count == recipe.ingredients.count ? [] : Set(recipe.ingredients.indices)
                        } label: { selected.count == recipe.ingredients.count ? Text("ביטול הכול") : Text("בחירת הכול") }.font(.app(14, .semibold)).foregroundStyle(Color.brand)
                    }
                    ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { i, l in
                        let p = IngredientLine(l); let (q, n) = Quantity.render(p, factor: mult, system: .original)
                        let inPantry = store.lib.pantry.contains { Catalog.shared.match($0)?.id != nil && Catalog.shared.match($0)?.id == Catalog.shared.match(l)?.id }
                        Button { if selected.contains(i) { selected.remove(i) } else { selected.insert(i) } } label: {
                            HStack(spacing: 12) {
                                Image(systemName: selected.contains(i) ? "checkmark.circle.fill" : "circle").font(.system(size: 22))
                                    .foregroundStyle(selected.contains(i) ? Color.dark : Color(hex: 0xCFCFD4))
                                IngredientThumb(item: Catalog.shared.match(l), size: 36)
                                (Text(q.map { qtyIso($0) + " " } ?? "").bold() + Text(n)).font(.app(15)).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                                Spacer()
                                if inPantry { Text("יש בבית").font(.app(11, .semibold)).foregroundStyle(Color.good) }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    let lines = selected.sorted().map { recipe.ingredients[$0] }
                    store.addToGrocery(lines: lines, recipeID: recipe.id, factor: mult); Haptic.success(); dismiss()
                } label: { CapsuleLabel(title: String(localized: "הוספת \(selected.count) פריטים"), kind: .dark) }
                .disabled(selected.isEmpty).opacity(selected.isEmpty ? 0.4 : 1)
                .padding(.horizontal, 20).padding(.vertical, 10).background(.white)
            }
            .navigationTitle("הוספה לרשימת הקניות").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.tint(.ink) } }
        }
        .onAppear {
            mult = factor
            let pantryIDs = Set(store.lib.pantry.compactMap { Catalog.shared.match($0)?.id })
            selected = Set(recipe.ingredients.indices.filter { i in
                let id = Catalog.shared.match(recipe.ingredients[i])?.id
                return !(id.map { pantryIDs.contains($0) || Pantry.staples.contains($0) } ?? false)
            })
        }
    }
}
