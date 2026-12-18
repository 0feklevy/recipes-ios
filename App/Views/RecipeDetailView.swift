import SwiftUI

struct RecipeDetailView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let recipeID: String

    @State private var tab = 0                 // 0 ingredients, 1 directions
    @State private var factor: Double = 1
    @State private var units: UnitSystem?
    @State private var showServings = false
    @State private var showSummary = false
    @State private var showFolders = false
    @State private var showEdit = false
    @State private var showPlan = false
    @State private var showGrocery = false
    @State private var showCook = false
    @State private var showTools = false
    @State private var subsFor: String?        // ingredient line
    @State private var showAllSubs = false
    @State private var confirmDelete = false
    @State private var scrolled = false
    @State private var checked = Set<Int>()

    private var recipe: Recipe? { store.recipe(recipeID) }
    private var system: UnitSystem { units ?? store.lib.unitSystem }

    var body: some View {
        Group {
            if let r = recipe { content(r) } else { Text("המתכון נמחק").foregroundStyle(Color.ink2) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            let a = ProcessInfo.processInfo.arguments
            if let i = a.firstIndex(of: "-screen"), i + 1 < a.count {
                switch a[i + 1] { case "directions": tab = 1; case "subs": showAllSubs = true; case "cook": showCook = true; case "tools": showTools = true; default: break }
            }
        }
    }

    @ViewBuilder private func content(_ r: Recipe) -> some View {
        ZStack(alignment: .top) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    hero(r)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: OffsetKey.self, value: g.frame(in: .named("scroll")).maxY)
                        })
                    head(r).padding(.horizontal, 16).padding(.top, 16)
                    Section {
                        Group {
                            if tab == 0 { ingredients(r) } else { directions(r) }
                        }
                        .padding(.horizontal, 16).padding(.top, 14)
                        lower(r).padding(.horizontal, 16).padding(.top, 26)
                    } header: {
                        segmented.padding(.horizontal, 16).padding(.vertical, 10)
                            .background(Color.white)
                            .padding(.top, scrolled ? 52 : 0)
                    }
                }
                .padding(.bottom, 120)
            }
            .coordinateSpace(name: "scroll")
            .ignoresSafeArea(edges: .top)
            .onPreferenceChange(OffsetKey.self) { v in
                let s = v < 110
                if s != scrolled { withAnimation(.easeOut(duration: 0.18)) { scrolled = s } }
            }

            topBar(r)
        }
        .background(Color.white)
        .overlay {
            if showTools {
                ToolsOverlay(recipe: r, factor: $factor, units: Binding(get: { system }, set: { units = $0 }),
                             open: { action in
                                 showTools = false
                                 switch action {
                                 case .grocery: showGrocery = true
                                 case .cook: showCook = true
                                 case .subs: showAllSubs = true
                                 case .plan: showPlan = true
                                 case .servings: showServings = true
                                 }
                             }, close: { withAnimation(.spring(duration: 0.35)) { showTools = false } })
                .transition(.opacity)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            FAB(isOpen: showTools) { Haptic.tap(); withAnimation(.spring(duration: 0.35)) { showTools.toggle() } }
                .padding(.trailing, 16).padding(.bottom, 24)
        }
        .sheet(isPresented: $showServings) { ServingsSheet(recipe: r, factor: $factor).presentationDetents([.height(330)]).presentationCornerRadius(24) }
        .sheet(isPresented: $showSummary) { SummarySheet(recipe: r).presentationDetents([.medium, .large]).presentationCornerRadius(24) }
        .sheet(isPresented: $showFolders) { SaveToFolderSheet(recipeID: r.id).presentationDetents([.medium, .large]).presentationCornerRadius(24) }
        .sheet(isPresented: $showPlan) { AddToPlanSheet(recipeID: r.id).presentationDetents([.height(420)]).presentationCornerRadius(24) }
        .sheet(isPresented: $showGrocery) { AddToGrocerySheet(recipe: r, factor: factor).presentationDetents([.large]).presentationCornerRadius(24) }
        .sheet(item: Binding(get: { subsFor.map { IdentStr(id: $0) } }, set: { subsFor = $0?.id })) { s in
            SubstitutionSheet(recipeID: r.id, line: s.id).presentationDetents([.medium, .large]).presentationCornerRadius(24)
        }
        .sheet(isPresented: $showAllSubs) { AllSubstitutionsSheet(recipeID: r.id).presentationDetents([.large]).presentationCornerRadius(24) }
        .fullScreenCover(isPresented: $showEdit) { EditRecipeView(recipe: r) }
        .fullScreenCover(isPresented: $showCook) { CookModeView(recipe: r, factor: factor, system: system) }
        .alert("למחוק את המתכון?", isPresented: $confirmDelete) {
            Button("כן, למחוק", role: .destructive) { store.delete(r.id); dismiss() }
            Button("ביטול", role: .cancel) {}
        } message: { Text("אי אפשר לבטל את הפעולה.") }
    }

    // MARK: top bar (circles over the hero, compact bar once scrolled)

    private func topBar(_ r: Recipe) -> some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: { CircleIcon(system: "chevron.backward") }
            if scrolled {
                Text(r.title).font(.app(17, .semibold)).lineLimit(1).frame(maxWidth: .infinity).transition(.opacity)
            } else { Spacer() }
            Menu { RecipeMenu(recipe: r, edit: { showEdit = true }, folder: { showFolders = true }, plan: { showPlan = true }, delete: { confirmDelete = true }) }
            label: { CircleIcon(system: "ellipsis") }
        }
        .padding(.horizontal, 16).padding(.bottom, 8)
        .background(scrolled ? Color.white.ignoresSafeArea(edges: .top) : Color.clear.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { if scrolled { Divider().overlay(Color.hairline) } }
    }

    // MARK: hero

    private func hero(_ r: Recipe) -> some View {
        Color.clear.frame(height: 400)
            .overlay(StoredImage(name: r.image, maxPixel: 1200))
            .clipped()
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.18)], startPoint: .center, endPoint: .bottom).allowsHitTesting(false)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Menu {
                        ForEach((1...5).reversed(), id: \.self) { n in
                            Button { var x = r; x.rating = n; store.update(x) } label: { Text(String(repeating: "★", count: n)) }
                        }
                        if r.rating != nil { Button("הסרת דירוג", role: .destructive) { var x = r; x.rating = nil; store.update(x) } }
                    } label: {
                        HStack(spacing: 4) {
                            (r.rating.map { Text(verbatim: "\($0).0") } ?? Text("דרגו")).font(.app(15, .semibold))
                            Image(systemName: "star.fill").font(.system(size: 12))
                        }
                        .foregroundStyle(Color.ink).padding(.horizontal, 12).frame(height: 32).background(Capsule().fill(.white))
                    }
                    if let a = r.author {
                        Link(destination: URL(string: r.permalink ?? "https://instagram.com/\(a)") ?? URL(string: "https://instagram.com")!) {
                            HStack(spacing: 6) {
                                Avatar(name: r.avatar, size: 24)
                                Text(ltr(a)).font(.app(15, .medium)).foregroundStyle(Color.ink).lineLimit(1)
                                Image(systemName: "chevron.forward").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.ink)
                            }
                            .padding(.leading, 6).padding(.trailing, 12).frame(height: 36).background(Capsule().fill(.white))
                        }
                    }
                }
                .padding(16)
            }
            .overlay(alignment: .bottomTrailing) {
                Button { showFolders = true } label: {
                    Image(systemName: store.lib.folders.contains { $0.recipeIDs.contains(r.id) } ? "folder.fill" : "plus")
                        .font(.system(size: 20, weight: .regular)).foregroundStyle(Color.ink)
                        .frame(width: 52, height: 52).background(RoundedRectangle(cornerRadius: 14).fill(.white))
                }
                .padding(16)
                .accessibilityLabel("הוספה לתיקייה")
            }
    }

    // MARK: title block

    private func head(_ r: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(r.title).font(.app(25, .semibold)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
            metaLine(r)
            if let s = r.summary ?? r.nutrition?.health_rationale_he ?? r.notes {
                Button { showSummary = true } label: {
                    HStack(alignment: .center, spacing: 8) {
                        Text(s).font(.app(15)).foregroundStyle(Color.ink2).lineLimit(2).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink)
                    }
                }
            }
            HStack(spacing: 12) {
                Button { showServings = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.arrow.down").font(.system(size: 14, weight: .semibold))
                        Text(servingsLabel(r)).font(.app(15, .semibold))
                    }
                    .foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(.white)).overlay(Capsule().stroke(Color(hex: 0xE2E2E2), lineWidth: 1))
                }
                Menu {
                    Picker("יחידות", selection: Binding(get: { system }, set: { units = $0 })) {
                        ForEach(UnitSystem.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                } label: { GradientPill(title: system == .original ? String(localized: "המרת יחידות") : system.label, icon: "arrow.triangle.2.circlepath") }
            }
            .padding(.top, 4)
            quickTiles(r).padding(.top, 6)
        }
    }

    private func metaLine(_ r: Recipe) -> some View {
        var parts: [String] = []
        if let p = r.prepMinutes { parts.append(String(localized: "הכנה: \(minutesText(p))")) }
        if let c = r.cookMinutes { parts.append(String(localized: "בישול: \(minutesText(c))")) }
        if parts.isEmpty, let t = r.totalMinutes { parts.append(String(localized: "זמן: \(minutesText(t))")) }
        if let d = r.nutrition?.difficulty { parts.append(String(localized: String.LocalizationValue(d))) }
        if let k = r.nutrition?.per_serving?.kcal { parts.append(String(localized: "\(Int(k)) קק״ל למנה")) }
        return HStack(spacing: 8) {
            ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                if i > 0 { Rectangle().fill(Color.stroke).frame(width: 1, height: 13) }
                Text(p).font(.app(14)).foregroundStyle(Color.ink2)
            }
        }
    }

    private func servingsLabel(_ r: Recipe) -> String {
        if let b = r.baseServings {
            let n = b * factor
            let s = Quantity.format(n, fractions: true)
            return n == 1 ? String(localized: "מנה אחת") : String(localized: "\(s) מנות")
        }
        return factor == 1 ? String(localized: "כמויות") : "×\(Quantity.format(factor, fractions: true))"
    }

    private func quickTiles(_ r: Recipe) -> some View {
        HStack(spacing: 10) {
            tile("מצב בישול", "frying.pan") { showCook = true }
            tile("החלפות", "arrow.left.arrow.right") { showAllSubs = true }
            tile("לקניות", "cart.badge.plus") { showGrocery = true }
            tile("לתכנון", "calendar.badge.plus") { showPlan = true }
        }
    }
    private func tile(_ t: String, _ icon: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 20, weight: .regular)).foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity).frame(height: 54).background(RoundedRectangle(cornerRadius: 14).fill(Color.tint))
                Text(LocalizedStringKey(t)).font(.app(12, .medium)).foregroundStyle(Color.ink)
            }
        }
        .buttonStyle(PressScale())
    }

    private var segmented: some View {
        HStack(spacing: 0) {
            ForEach(Array(["מרכיבים", "אופן ההכנה"].enumerated()), id: \.offset) { i, t in
                Button { withAnimation(.snappy(duration: 0.25)) { tab = i } } label: {
                    Text(LocalizedStringKey(t)).font(.app(15, .medium)).foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 36)
                        .background {
                            if tab == i { RoundedRectangle(cornerRadius: 10).fill(.white).shadow(color: .black.opacity(0.08), radius: 3, y: 1) }
                        }
                }
            }
        }
        .padding(4).background(RoundedRectangle(cornerRadius: 12).fill(Color.fill))
    }

    // MARK: ingredients

    private func ingredients(_ r: Recipe) -> some View {
        let lines = r.ingredients.map(IngredientLine.init)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("מרכיבים").font(.app(17, .semibold))
                Text("\(r.ingredients.count)").font(.app(15)).foregroundStyle(Color.ink3)
                Spacer()
                if !checked.isEmpty { Button("איפוס") { checked = [] }.font(.app(14, .medium)).foregroundStyle(Color.brand) }
            }
            .padding(.bottom, 6)
            if r.ingredients.isEmpty {
                Text("אין רשימת מרכיבים במקור.").font(.app(15)).foregroundStyle(Color.ink2).padding(.vertical, 12)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                if let g = line.group, i == 0 || lines[i - 1].group != g {
                    Text(g).font(.app(14, .semibold)).foregroundStyle(Color.brandDeep).padding(.top, 14).padding(.bottom, 2)
                }
                IngredientRow(line: line, factor: factor, system: system, checked: checked.contains(i),
                              hasSubs: Subs.shared.has(Catalog.shared.match(line.raw)?.id) || r.substitutions?.items.contains { $0.ingredient == line.raw } == true,
                              toggle: { if checked.contains(i) { checked.remove(i) } else { checked.insert(i) }; Haptic.tap() },
                              swap: { subsFor = line.raw })
                if i < lines.count - 1 { Divider().overlay(Color.hairline) }
            }
        }
        .padding(16).card()
    }

    // MARK: directions

    private func directions(_ r: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if r.steps.isEmpty {
                (r.completeness == "link_only" ? Text("המתכון המלא נמצא בקישור של היוצר.") : Text("אין הוראות הכנה במקור."))
                    .font(.app(15)).foregroundStyle(Color.ink2)
            }
            ForEach(Array(r.steps.enumerated()), id: \.offset) { i, s in
                VStack(alignment: .leading, spacing: 6) {
                    Text("שלב \(i + 1)").font(.app(15, .semibold)).foregroundStyle(Color.brandDeep)
                    Text(Quantity.convertTemperatures(s, system: system)).font(.app(16)).foregroundStyle(Color.ink)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !r.steps.isEmpty {
                Button { showCook = true } label: { CapsuleLabel(title: "התחלת בישול צעד אחר צעד", icon: "play.fill", kind: .dark) }
                    .padding(.top, 4)
            }
        }
        .padding(16).card()
    }

    // MARK: lower sections

    @ViewBuilder private func lower(_ r: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            if let n = r.nutrition { NutritionSection(n: n) }
            if let tip = r.substitutions?.whole_recipe_tip {
                infoCard(icon: "leaf.fill", title: "הדרך הכי טובה להבריא את המנה", text: tip, color: .good)
            }
            if let notes = r.notes, r.isRecipe { textSection("הערות", notes) }
            if let m = r.missing { infoCard(icon: "exclamationmark.circle", title: "מה לא צוין במקור", text: m, color: .warn) }
            if !r.tags.isEmpty {
                FlowLayout(spacing: 8) { ForEach(r.tags, id: \.self) { Chip(title: $0) } }
            }
            sources(r)
            PersonalNote(recipeID: r.id)
        }
    }

    private func textSection(_ t: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedStringKey(t)).font(.app(17, .semibold))
            Text(body).font(.app(15)).foregroundStyle(Color.ink2).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func infoCard(icon: String, title: String, text: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 4) {
                Text(LocalizedStringKey(title)).font(.app(15, .semibold))
                Text(text).font(.app(14)).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16).background(RoundedRectangle(cornerRadius: 16).fill(Color.tint))
    }

    private func sources(_ r: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("מקור").font(.app(17, .semibold))
            if let p = r.permalink, let u = URL(string: p) {
                Link(destination: u) { sourceRow(icon: "play.rectangle", title: "הפוסט המקורי", sub: u.host ?? "") }
            }
            if let e = r.externalURL, let u = URL(string: e) {
                Link(destination: u) { sourceRow(icon: "safari", title: "המתכון באתר היוצר", sub: u.host ?? "") }
            }
        }
    }
    private func sourceRow(icon: String, title: String, sub: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(Color.ink).frame(width: 40, height: 40).background(Circle().fill(Color.tint))
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title)).font(.app(15, .medium)).foregroundStyle(Color.ink)
                Text(ltr(sub)).font(.app(13)).foregroundStyle(Color.ink2)
            }
            Spacer()
            Image(systemName: "arrow.up.forward").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink3)
        }
    }
}

struct IdentStr: Identifiable { var id: String }

private struct OffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 1000
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

// MARK: - Ingredient row

struct IngredientRow: View {
    var line: IngredientLine
    var factor: Double
    var system: UnitSystem
    var checked: Bool
    var hasSubs: Bool
    var toggle: () -> Void
    var swap: () -> Void
    var body: some View {
        let cat = Catalog.shared.match(line.raw)
        let (q, name) = Quantity.render(line, factor: factor, system: system)
        HStack(spacing: 12) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    IngredientThumb(item: cat, size: 44).opacity(checked ? 0.45 : 1)
                    (Text(q.map { qtyIso($0) + " " } ?? "").font(.app(16, .semibold)) + Text(name).font(.app(16)))
                        .foregroundStyle(checked ? Color.ink3 : Color.ink)
                        .strikethrough(checked, color: .ink3)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: swap) {
                Image(systemName: "arrow.left.arrow.right").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hasSubs ? Color.brand : Color.ink3)
                    .frame(width: 32, height: 32).background(Circle().fill(hasSubs ? Color.pinkChip.opacity(0.6) : Color.field))
            }
            .accessibilityLabel(Text("תחליפים ל\(cat?.name ?? name)"))
        }
        .padding(.vertical, 9)
    }
}

// MARK: - ••• menu

struct RecipeMenu: View {
    @Environment(Store.self) private var store
    var recipe: Recipe
    var edit: (() -> Void)? = nil
    var folder: (() -> Void)? = nil
    var plan: (() -> Void)? = nil
    var delete: (() -> Void)? = nil
    var body: some View {
        Button { var r = recipe; r.favorite.toggle(); store.update(r); Haptic.tap() } label: {
            Label { recipe.favorite ? Text("הסרה מהמועדפים") : Text("הוספה למועדפים") } icon: { Image(systemName: recipe.favorite ? "heart.slash" : "heart") }
        }
        if let edit { Button(action: edit) { Label("עריכה", systemImage: "square.and.pencil") } }
        if let folder { Button(action: folder) { Label("הוספה לתיקייה", systemImage: "folder.badge.plus") } }
        if let plan { Button(action: plan) { Label("הוספה לתכנון", systemImage: "calendar.badge.plus") } }
        ShareLink(item: RecipeText.share(recipe)) { Label("שיתוף", systemImage: "square.and.arrow.up") }
        Button { store.addToGrocery(lines: recipe.ingredients, recipeID: recipe.id) } label: { Label("כל המרכיבים לקניות", systemImage: "cart.badge.plus") }
        if let delete { Divider(); Button(role: .destructive, action: delete) { Label("מחיקה", systemImage: "trash") } }
    }
}

enum RecipeText {
    static func share(_ r: Recipe) -> String {
        var s = r.title + "\n"
        if let a = r.author { s += String(localized: "מאת @\(a)") + "\n" }
        s += "\n" + String(localized: "מרכיבים") + ":\n" + r.ingredients.map { "• \($0)" }.joined(separator: "\n")
        s += "\n\n" + String(localized: "אופן ההכנה") + ":\n" + r.steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        if let p = r.permalink { s += "\n\n" + String(localized: "מקור") + ": \(p)" }
        return s
    }
}

// MARK: - Sheets

struct ServingsSheet: View {
    var recipe: Recipe
    @Binding var factor: Double
    @Environment(\.dismiss) private var dismiss
    @State private var local: Double = 1
    var body: some View {
        VStack(spacing: 22) {
            Text("כמה מנות?").font(.app(20, .semibold)).padding(.top, 24)
            HStack(spacing: 10) {
                ForEach([0.5, 1, 2, 3], id: \.self) { m in
                    Button { local = m } label: {
                        Text(m == 0.5 ? "½x" : "\(Int(m))x").font(.app(16, .semibold)).frame(maxWidth: .infinity).frame(height: 44)
                            .foregroundStyle(local == m ? .white : Color.ink)
                            .background(Capsule().fill(local == m ? Color.dark : Color.field))
                    }
                }
            }
            HStack {
                Button { local = max(0.25, local - (recipe.baseServings.map { 1 / $0 } ?? 0.25)) } label: { stepIcon("minus") }
                Spacer()
                VStack(spacing: 2) {
                    if let b = recipe.baseServings {
                        Text(Quantity.format(b * local, fractions: true)).font(.app(34, .semibold))
                        Text("מנות").font(.app(14)).foregroundStyle(Color.ink2)
                    } else {
                        Text("×" + Quantity.format(local, fractions: true)).font(.app(34, .semibold))
                        Text("מכפיל כמויות").font(.app(14)).foregroundStyle(Color.ink2)
                    }
                }
                Spacer()
                Button { local += recipe.baseServings.map { 1 / $0 } ?? 0.25 } label: { stepIcon("plus") }
            }
            .padding(.horizontal, 20)
            Button { factor = local; dismiss() } label: { CapsuleLabel(title: "אישור", kind: .dark) }
        }
        .padding(.horizontal, 20)
        .onAppear { local = factor }
    }
    private func stepIcon(_ s: String) -> some View {
        Image(systemName: s).font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.ink).frame(width: 48, height: 48).background(Circle().fill(Color.field))
    }
}

struct SummarySheet: View {
    var recipe: Recipe
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(recipe.title).font(.app(22, .semibold))
                if let o = recipe.titleOriginal { Text(ltr(o)).font(.app(14)).foregroundStyle(Color.ink2) }
                if let s = recipe.summary { Text(s).font(.app(16)).lineSpacing(3) }
                if let h = recipe.nutrition?.health_rationale_he { Text(h).font(.app(15)).foregroundStyle(Color.ink2) }
                if let n = recipe.notes { Text(n).font(.app(15)).foregroundStyle(Color.ink2) }
            }
            .padding(24)
        }
    }
}

struct PersonalNote: View {
    @Environment(Store.self) private var store
    var recipeID: String
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ההערות שלי").font(.app(17, .semibold))
            TextField("מה שינית, מה יצא, מה לעשות בפעם הבאה…", text: $text, axis: .vertical)
                .font(.app(15)).lineLimit(2...8).focused($focused)
                .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(Color.field))
                .onChange(of: focused) { _, f in
                    if !f, var r = store.recipe(recipeID) { r.personalNote = text.isEmpty ? nil : text; store.update(r) }
                }
        }
        .onAppear { text = store.recipe(recipeID)?.personalNote ?? "" }
    }
}

// MARK: - Nutrition

struct NutritionSection: View {
    var n: Nutrition
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("ערכים תזונתיים למנה").font(.app(17, .semibold))
                Spacer()
                if let s = n.health_score { HealthBadge(score: s) }
            }
            if let p = n.per_serving {
                HStack(spacing: 10) {
                    ring(value: p.kcal, unit: "קק״ל", label: p.kcal_low.flatMap { lo in p.kcal_high.map { "\(Int(lo))–\(Int($0))" } } ?? String(localized: "אנרגיה"), color: .brand, frac: (p.kcal ?? 0) / 800)
                    ring(value: p.protein_g, unit: "ג׳", label: "חלבון", color: Color(hex: 0xE84A8A), frac: (p.protein_g ?? 0) / 50)
                    ring(value: p.carbs_g, unit: "ג׳", label: "פחמימות", color: Color(hex: 0xF5A524), frac: (p.carbs_g ?? 0) / 90)
                    ring(value: p.fat_g, unit: "ג׳", label: "שומן", color: Color(hex: 0x4C8DF6), frac: (p.fat_g ?? 0) / 40)
                }
                HStack(spacing: 0) {
                    small("סיבים", p.fiber_g, "ג׳"); small("סוכר", p.sugar_g, "ג׳"); small("נתרן", p.sodium_mg, "מ״ג")
                }
                .padding(.vertical, 10).background(RoundedRectangle(cornerRadius: 12).fill(Color.tint))
            }
            if let r = n.health_rationale_he { Text(r).font(.app(14)).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true) }
            let tags = (n.tags_he ?? [])
            if !tags.isEmpty { FlowLayout(spacing: 6) { ForEach(tags, id: \.self) { t in Text(t).font(.app(13, .medium)).foregroundStyle(Color.good).padding(.horizontal, 10).frame(height: 28).background(Capsule().fill(Color.good.opacity(0.1))) } } }
            if let a = n.allergens_he, !a.isEmpty {
                Text("אלרגנים: \(a.joined(separator: ", "))").font(.app(13)).foregroundStyle(Color.ink2)
            }
            if let as_ = n.assumptions_he {
                Text(verbatim: (n.source_stated == true ? String(localized: "לפי המקור. ") : String(localized: "הערכה (\(conf)). ")) + as_).font(.app(12)).foregroundStyle(Color.ink3).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16).card()
    }
    private var conf: String { switch n.confidence { case "high": String(localized: "ביטחון גבוה"); case "low": String(localized: "ביטחון נמוך"); default: String(localized: "ביטחון בינוני") } }
    private func ring(value: Double?, unit: String, label: String, color: Color, frac: Double) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(color.opacity(0.15), lineWidth: 6)
                Circle().trim(from: 0, to: min(1, max(0.02, frac))).stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text(value.map { String(Int($0.rounded())) } ?? "–").font(.app(16, .semibold))
                    Text(LocalizedStringKey(unit)).font(.app(10)).foregroundStyle(Color.ink2)
                }
            }
            .frame(width: 66, height: 66)
            Text(LocalizedStringKey(label)).font(.app(12)).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
    private func small(_ t: String, _ v: Double?, _ u: String) -> some View {
        VStack(spacing: 2) {
            (v.map { Text("\(Int($0.rounded())) ") + Text(LocalizedStringKey(u)) } ?? Text("–")).font(.app(15, .semibold))
            Text(LocalizedStringKey(t)).font(.app(12)).foregroundStyle(Color.ink2)
        }.frame(maxWidth: .infinity)
    }
}

struct HealthBadge: View {
    var score: Double
    var body: some View {
        let c: Color = score >= 7 ? .good : score >= 5 ? .warn : .brand
        HStack(spacing: 4) {
            Image(systemName: "heart.text.square.fill").font(.system(size: 13))
            Text("בריאות \(Int(score))/10").font(.app(13, .semibold))
        }
        .foregroundStyle(c).padding(.horizontal, 10).frame(height: 28).background(Capsule().fill(c.opacity(0.1)))
    }
}

// MARK: - FAB tools overlay (Osta: pink scrim + stacked white cards)

enum ToolAction { case grocery, cook, subs, plan, servings }

struct ToolsOverlay: View {
    var recipe: Recipe
    @Binding var factor: Double
    @Binding var units: UnitSystem
    var open: (ToolAction) -> Void
    var close: () -> Void
    @State private var appear = false
    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [.white.opacity(0.0), Color(hex: 0xF27C98).opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .background(.ultraThinMaterial.opacity(0.6))
                .ignoresSafeArea().onTapGesture(perform: close)
            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("כמויות ויחידות").font(.app(16, .semibold))
                    HStack(spacing: 8) {
                        ForEach(UnitSystem.allCases, id: \.self) { u in
                            Button { units = u } label: { Chip(title: u.label, selected: units == u) }
                        }
                    }
                    Button { open(.servings) } label: {
                        HStack { Image(systemName: "arrow.up.arrow.down"); Text("שינוי מספר מנות"); Spacer(); Text("×" + Quantity.format(factor, fractions: true)).foregroundStyle(Color.ink2) }
                            .font(.app(15, .medium)).foregroundStyle(Color.ink)
                    }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 18).fill(.white))
                actionCard("הוספת מרכיבים לרשימת הקניות", "cart.badge.plus") { open(.grocery) }
                actionCard("החלפת מרכיבים", "arrow.left.arrow.right") { open(.subs) }
                actionCard("מצב בישול צעד אחר צעד", "frying.pan") { open(.cook) }
                actionCard("הוספה לתכנון הארוחות", "calendar.badge.plus") { open(.plan) }
            }
            .padding(.horizontal, 16).padding(.bottom, 100)
            .offset(y: appear ? 0 : 40).opacity(appear ? 1 : 0)
        }
        .onAppear { withAnimation(.spring(duration: 0.4)) { appear = true } }
    }
    private func actionCard(_ t: String, _ icon: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 18)).frame(width: 36, height: 36).background(Circle().fill(Color.tint))
                Text(t).font(.app(15, .medium))
                Spacer()
                Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.ink3)
            }
            .foregroundStyle(Color.ink).padding(.horizontal, 14).frame(height: 58)
            .background(RoundedRectangle(cornerRadius: 18).fill(.white))
        }
    }
}
