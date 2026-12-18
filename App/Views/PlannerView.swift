import SwiftUI

struct PlannerView: View {
    @Environment(Store.self) private var store
    @State private var weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
    @State private var selected = Calendar.current.startOfDay(for: .now)
    @State private var pick: (Date, String)?
    @State private var showPick = false
    private let meals = ["בוקר", "צהריים", "ערב"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("תכנון ארוחות").font(.app(26, .bold))
                        Spacer()
                        Menu {
                            Button { addWeekToGrocery() } label: { Label("כל השבוע לרשימת הקניות", systemImage: "cart.badge.plus") }
                            Button { autofill() } label: { Label("מילוי אוטומטי לשבוע", systemImage: "wand.and.stars") }
                            Button(role: .destructive) { clearWeek() } label: { Label("ניקוי השבוע", systemImage: "trash") }
                        } label: { CircleIcon(system: "ellipsis") }
                    }
                    .padding(.top, 8)
                    weekStrip
                    ForEach(days, id: \.self) { d in dayCard(d).id(d) }
                }
                .padding(.horizontal, 16).padding(.bottom, 100)
            }
            .background(Color.white)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { RecipeDetailView(recipeID: $0) }
            .sheet(isPresented: $showPick) {
                if let p = pick { PickRecipeSheet(day: p.0, meal: p.1).presentationDetents([.large]).presentationCornerRadius(24) }
            }
        }
    }

    private var days: [Date] { (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: weekStart) } }

    private var weekStrip: some View {
        HStack(spacing: 6) {
            Button { shift(-7) } label: { Image(systemName: "chevron.backward").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.ink).frame(width: 28, height: 56) }
            ForEach(days, id: \.self) { d in
                let isSel = Calendar.current.isDate(d, inSameDayAs: selected)
                let has = !store.plan(on: d).isEmpty
                Button { selected = d } label: {
                    VStack(spacing: 4) {
                        Text(d.formatted(.dateTime.weekday(.narrow).locale(Locale(identifier: "he_IL")))).font(.app(12, .medium))
                        Text(d.formatted(.dateTime.day())).font(.app(17, .semibold))
                        Circle().fill(has ? (isSel ? Color.white : Color.brand) : .clear).frame(width: 5, height: 5)
                    }
                    .foregroundStyle(isSel ? .white : (Calendar.current.isDateInToday(d) ? Color.brand : Color.ink))
                    .frame(maxWidth: .infinity).frame(height: 66)
                    .background(Capsule().fill(isSel ? Color.dark : Color.field))
                }
            }
            Button { shift(7) } label: { Image(systemName: "chevron.forward").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.ink).frame(width: 28, height: 56) }
        }
    }

    private func dayCard(_ d: Date) -> some View {
        let entries = store.plan(on: d)
        let isSel = Calendar.current.isDate(d, inSameDayAs: selected)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "he_IL")))).font(.app(17, .semibold))
                if Calendar.current.isDateInToday(d) { Text("היום").font(.app(12, .semibold)).foregroundStyle(.white).padding(.horizontal, 8).frame(height: 22).background(Capsule().fill(Color.brand)) }
                Spacer()
                let kcal = entries.compactMap { store.recipe($0.recipeID)?.nutrition?.per_serving?.kcal }.reduce(0, +)
                if kcal > 0 { Text("\(Int(kcal)) קק״ל").font(.app(13)).foregroundStyle(Color.ink2) }
            }
            ForEach(meals, id: \.self) { m in
                let es = entries.filter { $0.meal == m }
                HStack(alignment: .top, spacing: 10) {
                    Text(m).font(.app(13, .medium)).foregroundStyle(Color.ink2).frame(width: 52, alignment: .leading).padding(.top, 14)
                    VStack(spacing: 8) {
                        ForEach(es) { e in
                            if let r = store.recipe(e.recipeID) {
                                NavigationLink(value: r.id) {
                                    HStack(spacing: 10) {
                                        StoredImage(name: r.image, maxPixel: 160).frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 10))
                                        Text(r.title).font(.app(14, .medium)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                                        Spacer()
                                        Button { store.lib.plan.removeAll { $0.id == e.id }; store.save() } label: {
                                            Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.ink3).frame(width: 26, height: 26)
                                        }
                                    }
                                    .padding(6).background(RoundedRectangle(cornerRadius: 14).fill(.white)).overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.hairline))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Button { pick = (d, m); showPick = true } label: {
                            HStack { Image(systemName: "plus"); Text("הוספה") }.font(.app(13, .medium)).foregroundStyle(Color.ink2)
                                .frame(maxWidth: .infinity).frame(height: 40)
                                .background(RoundedRectangle(cornerRadius: 12).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(Color(hex: 0xD5D5DA)))
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(isSel ? Color.tint : .white))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(isSel ? Color.clear : Color(hex: 0xEEEEEE)))
    }

    private func shift(_ n: Int) {
        weekStart = Calendar.current.date(byAdding: .day, value: n, to: weekStart) ?? weekStart
        selected = weekStart
    }
    private func addWeekToGrocery() {
        let ids = days.flatMap { store.plan(on: $0).map(\.recipeID) }
        for id in Set(ids) { if let r = store.recipe(id) { store.addToGrocery(lines: r.ingredients, recipeID: r.id) } }
        store.showToast(ids.isEmpty ? "אין מתכונים בשבוע הזה" : "המרכיבים של השבוע נוספו לקניות")
    }
    private func autofill() {
        let used = Set(store.lib.plan.map(\.recipeID))
        var pool = store.recipes.filter { $0.isRecipe && $0.completeness == "full" && ["עיקריות", "מרקים"].contains($0.category) && !used.contains($0.id) }.shuffled()
        for d in days where store.plan(on: d).filter({ $0.meal == "ערב" }).isEmpty {
            guard let r = pool.popLast() else { break }
            store.lib.plan.append(PlanEntry(day: Store.dayKey(d), meal: "ערב", recipeID: r.id))
        }
        store.save(); store.showToast("ארוחות הערב של השבוע מולאו")
    }
    private func clearWeek() {
        let keys = Set(days.map(Store.dayKey))
        store.lib.plan.removeAll { keys.contains($0.day) }; store.save()
    }
}

struct PickRecipeSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var day: Date
    var meal: String
    @State private var q = ""
    var body: some View {
        let rs = store.recipes.filter { $0.isRecipe && (q.isEmpty || Search.text($0).contains(Search.norm(q))) }
        NavigationStack {
            List(rs) { r in
                Button { store.addToPlan(r.id, day: day, meal: meal); dismiss() } label: { RecipeRow(recipe: r) }
            }
            .listStyle(.plain)
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "חיפוש מתכון")
            .navigationTitle("\(meal), \(day.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "he_IL"))))").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.tint(.ink) } }
        }
    }
}

struct AddToPlanSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let recipeID: String
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var meal = "ערב"
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("הוספה לתכנון").font(.app(20, .semibold)).padding(.top, 24)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(0..<14, id: \.self) { i in
                        let d = Calendar.current.date(byAdding: .day, value: i, to: Calendar.current.startOfDay(for: .now))!
                        let sel = Calendar.current.isDate(d, inSameDayAs: day)
                        Button { day = d } label: {
                            VStack(spacing: 3) {
                                Text(i == 0 ? "היום" : d.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "he_IL")))).font(.app(12, .medium))
                                Text(d.formatted(.dateTime.day())).font(.app(18, .semibold))
                            }
                            .foregroundStyle(sel ? .white : Color.ink).frame(width: 56, height: 64)
                            .background(RoundedRectangle(cornerRadius: 16).fill(sel ? Color.dark : Color.field))
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                ForEach(["בוקר", "צהריים", "ערב"], id: \.self) { m in
                    Button { meal = m } label: { Chip(title: m, selected: meal == m) }
                }
            }
            Spacer()
            Button { store.addToPlan(recipeID, day: day, meal: meal); Haptic.success(); dismiss() } label: { CapsuleLabel(title: "הוספה", kind: .dark) }
        }
        .padding(.horizontal, 20).padding(.bottom, 16)
    }
}
