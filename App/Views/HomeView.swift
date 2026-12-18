import SwiftUI

enum SortKey: String, CaseIterable, Identifiable {
    case recent, title, time, kcal, protein, health, pantry
    var id: String { rawValue }
    var label: String {
        switch self {
        case .recent: String(localized: "הכי חדשים"); case .title: String(localized: "א–ת"); case .time: String(localized: "הכי מהירים"); case .kcal: String(localized: "הכי פחות קלוריות")
        case .protein: String(localized: "הכי הרבה חלבון"); case .health: String(localized: "ציון בריאות"); case .pantry: String(localized: "לפי מה שיש בבית")
        }
    }
}

struct Filters: Equatable {
    var category: String?
    var maxTime: Int?
    var onlyComplete = false
    var onlyFavorites = false
    var nutriTags: Set<String> = []
    var goals: Set<NutriGoal> = []
    var source: String?
    var sort: SortKey = .recent
    var isActive: Bool { maxTime != nil || onlyComplete || onlyFavorites || !nutriTags.isEmpty || !goals.isEmpty || source != nil || sort != .recent }
}

/// Numeric nutrition filters (same as the HTML app): ≤300 kcal, health 7+, protein 25 g+.
enum NutriGoal: String, CaseIterable, Hashable {
    case lowKcal, healthy, protein
    var label: LocalizedStringKey {
        switch self { case .lowKcal: "עד 300 קלוריות"; case .healthy: "ציון בריאות 7+"; case .protein: "חלבון 25 גרם+" }
    }
    func ok(_ r: Recipe) -> Bool {
        let n = r.nutrition
        switch self {
        case .lowKcal: return (n?.per_serving?.kcal ?? .infinity) <= 300
        case .healthy: return (n?.health_score ?? 0) >= 7
        case .protein: return (n?.per_serving?.protein_g ?? 0) >= 25
        }
    }
}

enum RecipeSource {
    static func label(_ origin: String) -> LocalizedStringKey {
        switch origin { case "album": "אלבום אוכלים"; case "osta": "Osta"; case "import": "יובאו"; default: "ידני" }
    }
}

enum Search {
    static func norm(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "[\"'׳״־\\-]", with: "", options: .regularExpression)
    }
    static func text(_ r: Recipe) -> String {
        norm(([r.title, r.titleOriginal ?? "", r.author ?? "", r.category] + r.tags + r.ingredients + (r.nutrition?.tags_he ?? [])).joined(separator: " "))
    }
}

/// Pantry matching: how many of a recipe's real ingredients the user has.
enum Pantry {
    static let staples: Set<String> = ["water", "salt", "black-pepper", "neutral-oil", "olive-oil", "sugar"]
    static func score(_ r: Recipe, have: [String]) -> (have: Int, total: Int, missing: [String]) {
        let haveIDs = Set(have.compactMap { Catalog.shared.match($0)?.id })
        let haveWords = have.map(Search.norm)
        var seen = Set<String>(); var h = 0; var missing: [String] = []
        for line in r.ingredients {
            let cat = Catalog.shared.match(line)
            let key = cat?.id ?? line
            if let id = cat?.id, staples.contains(id) { continue }
            if seen.contains(key) { continue }
            seen.insert(key)
            let n = Search.norm(line)
            if let id = cat?.id, haveIDs.contains(id) { h += 1 }
            else if haveWords.contains(where: { !$0.isEmpty && n.contains($0) }) { h += 1 }
            else { missing.append(cat?.name ?? IngredientLine(line).name) }
        }
        return (h, seen.count, missing)
    }
}

struct HomeView: View {
    @Environment(Store.self) private var store
    @Binding var showAdd: Bool
    @State private var query = ""
    @State private var mode = 0           // 0 recipes, 1 folders
    @State private var listLayout = false
    @State private var filters = Filters()
    @State private var showFilters = false
    @State private var showPantry = false
    @State private var showNewFolder = false
    @State private var path = NavigationPath()
    @FocusState private var searchFocused: Bool

    private let cats = ["מרקים", "עיקריות", "סלטים", "תוספות", "מאפים וקינוחים", "ארוחות בוקר", "משקאות", "אחר"]

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    searchField
                    toggles
                    if mode == 0 {
                        if query.isEmpty && !filters.isActive && filters.category == nil && !store.lib.folders.isEmpty {
                            foldersStrip
                        }
                        categoryChips
                        if !store.lib.pantry.isEmpty && filters.sort == .pantry { pantryBanner }
                        recipesSection
                    } else {
                        foldersGrid
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 110)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Color.white)
            .overlay(alignment: .bottomTrailing) {
                FAB { Haptic.tap(); showAdd = true }.padding(.trailing, 16).padding(.bottom, 14)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in RecipeDetailView(recipeID: id) }
            .navigationDestination(for: Folder.self) { f in FolderDetailView(folderID: f.id) }
            .sheet(isPresented: $showFilters) { FilterSheet(filters: $filters).presentationDetents([.medium, .large]).presentationCornerRadius(24) }
            .sheet(isPresented: $showPantry) {
                PantrySheet { filters.sort = .pantry }.presentationDetents([.medium, .large]).presentationCornerRadius(24)
            }
            .sheet(isPresented: $showNewFolder) { NewFolderSheet().presentationDetents([.height(260)]).presentationCornerRadius(24) }
            .onAppear { if ProcessInfo.processInfo.arguments.contains("-screen"), let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-screen") { demo(ProcessInfo.processInfo.arguments[i + 1]) } }
        }
    }

    private func demo(_ s: String) {
        let first = store.recipes.first { $0.isRecipe && $0.completeness == "full" && $0.image != nil }
        switch s {
        case "recipe", "directions", "subs", "cook", "tools": if let r = first { path.append(r.id) }
        case "folder": if let f = store.lib.folders.first { path.append(f) }
        case "folders": mode = 1
        case "pantry": showPantry = true
        case "filters": showFilters = true
        default: break
        }
    }

    // MARK: header

    private var header: some View {
        HStack(alignment: .center) {
            Text("המתכונים שלי")
                .font(.system(size: 27, weight: .bold, design: .serif))
                .foregroundStyle(Color.brandDeep)
            Spacer()
            HStack(spacing: 18) {
                Button { showPantry = true } label: {
                    Image(systemName: "refrigerator").font(.system(size: 21, weight: .regular)).foregroundStyle(Color.ink)
                        .overlay(alignment: .topTrailing) {
                            if !store.lib.pantry.isEmpty { Circle().fill(Color.brand).frame(width: 8, height: 8).offset(x: 3, y: -2) }
                        }
                }
                .accessibilityLabel("מה יש לי בבית")
                Button { showFilters = true } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 20, weight: .regular)).foregroundStyle(Color.ink)
                        .overlay(alignment: .topTrailing) {
                            if filters.isActive { Circle().fill(Color.brand).frame(width: 8, height: 8).offset(x: 3, y: -2) }
                        }
                }
                .accessibilityLabel("סינון ומיון")
            }
        }
        .padding(.top, 6)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium)).foregroundStyle(Color.ink2)
                TextField("חיפוש מתכון, מרכיב או יוצר…", text: $query)
                    .font(.app(16)).focused($searchFocused).submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.ink3) }
                }
            }
            .padding(.horizontal, 16).frame(height: 46)
            .background(Capsule().fill(Color.field))
            if searchFocused {
                Button("ביטול") { query = ""; searchFocused = false }.font(.app(15, .medium)).foregroundStyle(Color.ink)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: searchFocused)
    }

    private var toggles: some View {
        HStack(spacing: 8) {
            ForEach(Array(["מתכונים", "תיקיות"].enumerated()), id: \.offset) { i, t in
                Button { withAnimation(.snappy) { mode = i } } label: {
                    Text(LocalizedStringKey(t)).font(.app(15, .semibold)).frame(maxWidth: .infinity).frame(height: 36)
                        .foregroundStyle(mode == i ? Color.brand : Color.ink2)
                        .background(Capsule().fill(mode == i ? Color.pinkChip : Color.field))
                }
            }
            Button { withAnimation(.snappy) { listLayout.toggle() } } label: {
                Image(systemName: listLayout ? "square.grid.2x2" : "list.bullet").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.ink).frame(width: 36, height: 36).background(Circle().fill(Color.field))
            }
            .accessibilityLabel(listLayout ? Text("תצוגת רשת") : Text("תצוגת רשימה"))
        }
    }

    // MARK: folders

    private var foldersStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation { mode = 1 } } label: { SectionHeader(title: "תיקיות") }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    NewFolderTile { showNewFolder = true }
                    ForEach(store.lib.folders) { f in
                        NavigationLink(value: f) { FolderTile(folder: f, size: 100) }.buttonStyle(.plain)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private var foldersGrid: some View {
        let fs = store.lib.folders.filter { query.isEmpty || Search.norm($0.name).contains(Search.norm(query)) }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], alignment: .leading, spacing: 18) {
            NewFolderTile(big: true) { showNewFolder = true }
            ForEach(fs) { f in
                NavigationLink(value: f) { FolderTile(folder: f, size: nil) }.buttonStyle(.plain)
            }
        }
    }

    // MARK: recipes

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { filters.category = nil } label: { Chip(title: "הכול", selected: filters.category == nil) }
                Button { filters.onlyFavorites.toggle() } label: { Chip(title: "מועדפים", selected: filters.onlyFavorites, icon: "heart.fill") }
                ForEach(cats.filter { c in store.recipes.contains { $0.category == c } }, id: \.self) { c in
                    Button { filters.category = filters.category == c ? nil : c } label: { Chip(title: c, selected: filters.category == c) }
                }
            }
        }
        .scrollClipDisabled()
    }

    private var pantryBanner: some View {
        Button { showPantry = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "refrigerator.fill").foregroundStyle(Color.brand)
                Text("ממוין לפי מה שיש לך: \(store.lib.pantry.prefix(4).joined(separator: ", ") + (store.lib.pantry.count > 4 ? "…" : ""))")
                    .font(.app(14, .medium)).foregroundStyle(Color.ink).lineLimit(1)
                Spacer()
                Text("עריכה").font(.app(14, .semibold)).foregroundStyle(Color.brand)
            }
            .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(Color.tint))
        }
    }

    private var visible: [Recipe] {
        let q = Search.norm(query.trimmingCharacters(in: .whitespaces))
        let terms = q.split(separator: " ").map(String.init)
        var rs = store.recipes.filter { r in
            if let c = filters.category, r.category != c { return false }
            if filters.onlyFavorites && !r.favorite { return false }
            if filters.onlyComplete && r.completeness != "full" { return false }
            if let m = filters.maxTime { guard let t = r.totalMinutes, t <= m else { return false } }
            if !filters.goals.allSatisfy({ $0.ok(r) }) { return false }
            if let src = filters.source, r.origin != src { return false }
            if !filters.nutriTags.isEmpty {
                let tags = Set(r.nutrition?.tags_he ?? [])
                if !filters.nutriTags.isSubset(of: tags) { return false }
            }
            if !terms.isEmpty {
                let t = Search.text(r)
                if !terms.allSatisfy({ t.contains($0) }) { return false }
            }
            return true
        }
        switch filters.sort {
        case .recent: rs.sort { $0.createdAt > $1.createdAt }
        case .title: rs.sort { $0.title.localizedCompare($1.title) == .orderedAscending }
        case .time: rs.sort { ($0.totalMinutes ?? 9999) < ($1.totalMinutes ?? 9999) }
        case .kcal: rs.sort { ($0.nutrition?.per_serving?.kcal ?? 9999) < ($1.nutrition?.per_serving?.kcal ?? 9999) }
        case .protein: rs.sort { ($0.nutrition?.per_serving?.protein_g ?? -1) > ($1.nutrition?.per_serving?.protein_g ?? -1) }
        case .health: rs.sort { ($0.nutrition?.health_score ?? -1) > ($1.nutrition?.health_score ?? -1) }
        case .pantry:
            let have = store.lib.pantry
            func ratio(_ r: Recipe) -> Double { let s = Pantry.score(r, have: have); return s.total == 0 ? 0 : Double(s.have) / Double(s.total) + Double(s.have) * 0.001 }
            rs.sort { ratio($0) > ratio($1) }
        }
        return rs
    }

    private var recipesSection: some View {
        let rs = visible
        let pending = store.queue
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: query.isEmpty ? "מתכונים" : "תוצאות", chevron: false)
                Text("\(rs.count)").font(.app(15, .medium)).foregroundStyle(Color.ink3)
            }
            if rs.isEmpty && pending.isEmpty {
                VStack(spacing: 14) {
                    (query.isEmpty ? Text("אין מתכונים שמתאימים לסינון") : Text("לא נמצא מתכון שמתאים לחיפוש")).font(.app(15)).foregroundStyle(Color.ink2)
                    Button { query = ""; filters = Filters() } label: { CapsuleLabel(title: "ניקוי החיפוש", kind: .dark, height: 44, full: false) }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 40)
            } else if listLayout {
                LazyVStack(spacing: 0) {
                    ForEach(pending) { PendingRow(item: $0) }
                    ForEach(rs) { r in
                        NavigationLink(value: r.id) { RecipeRow(recipe: r, pantry: filters.sort == .pantry ? store.lib.pantry : nil) }.buttonStyle(.plain)
                        Divider().overlay(Color.hairline)
                    }
                }
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], alignment: .leading, spacing: 20) {
                    ForEach(pending) { PendingCard(item: $0) }
                    ForEach(rs) { r in
                        NavigationLink(value: r.id) { RecipeCard(recipe: r, pantry: filters.sort == .pantry ? store.lib.pantry : nil) }
                            .buttonStyle(PressScale())
                            .contextMenu { RecipeMenu(recipe: r) }
                    }
                }
            }
        }
    }
}

// MARK: - Cards

struct RecipeCard: View {
    var recipe: Recipe
    var pantry: [String]? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.aspectRatio(4/5, contentMode: .fit)
                .overlay(StoredImage(name: recipe.image, maxPixel: 600))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .topTrailing) {
                    if recipe.favorite {
                        Image(systemName: "heart.fill").font(.system(size: 12)).foregroundStyle(Color.brand)
                            .frame(width: 26, height: 26).background(Circle().fill(.white)).padding(8)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let p = pantry {
                        let s = Pantry.score(recipe, have: p)
                        (s.missing.isEmpty ? Text("יש הכול ✓") : Text("חסרים \(s.missing.count)"))
                            .font(.app(12, .semibold)).foregroundStyle(s.missing.isEmpty ? .white : Color.ink)
                            .padding(.horizontal, 9).frame(height: 24)
                            .background(Capsule().fill(s.missing.isEmpty ? Color.good : .white)).padding(8)
                    } else if recipe.completeness != "full" && recipe.isRecipe {
                        Text("חלקי").font(.app(11, .semibold)).foregroundStyle(Color.ink2)
                            .padding(.horizontal, 8).frame(height: 22).background(Capsule().fill(.white.opacity(0.92))).padding(8)
                    }
                }
                .overlay(alignment: .bottomLeading) { Avatar(name: recipe.avatar, size: 30).padding(8) }
            Text(recipe.title).font(.app(15, .semibold)).foregroundStyle(Color.ink).lineLimit(2)
                .multilineTextAlignment(.leading).padding(.top, 8)
            Text(meta).font(.app(13)).foregroundStyle(Color.ink2).lineLimit(1).padding(.top, 2)
        }
    }
    private var meta: String {
        var parts: [String] = []
        if let a = recipe.author { parts.append(a) }
        if let k = recipe.nutrition?.per_serving?.kcal { parts.append(String(localized: "\(Int(k)) קק״ל")) }
        else if let t = recipe.totalMinutes { parts.append(minutesText(t)) }
        return parts.joined(separator: " · ")
    }
}

struct RecipeRow: View {
    var recipe: Recipe
    var pantry: [String]? = nil
    var body: some View {
        HStack(spacing: 12) {
            StoredImage(name: recipe.image, maxPixel: 200).frame(width: 56, height: 56).clipShape(Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(recipe.title).font(.app(15, .semibold)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text([recipe.author, recipe.totalMinutes.map(minutesText)].compactMap { $0 }.joined(separator: " · "))
                    .font(.app(13)).foregroundStyle(Color.ink2).lineLimit(1)
            }
            Spacer()
            if let p = pantry {
                let s = Pantry.score(recipe, have: p)
                Text("\(s.have)/\(s.total)").font(.app(13, .semibold)).foregroundStyle(s.missing.isEmpty ? Color.good : Color.ink2)
            }
        }
        .padding(.vertical, 10).contentShape(Rectangle())
    }
}

struct PendingCard: View {
    @Environment(Store.self) private var store
    var item: PendingImport
    @State private var shimmer = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RoundedRectangle(cornerRadius: 14).fill(Color.tint).aspectRatio(4/5, contentMode: .fit)
                .overlay {
                    VStack(spacing: 12) {
                        if item.status == .failed {
                            Image(systemName: "exclamationmark.triangle").font(.system(size: 26)).foregroundStyle(Color.brand)
                            (item.error.map { Text(verbatim: $0) } ?? Text("הייבוא נכשל")).font(.app(12)).foregroundStyle(Color.ink2).multilineTextAlignment(.center).lineLimit(4).padding(.horizontal, 10)
                            HStack(spacing: 6) {
                                Button { store.retry(item.id) } label: { CapsuleLabel(title: "נסה שוב", kind: .dark, height: 32, full: false) }
                                Button { store.dismiss(item.id) } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.ink2).frame(width: 32, height: 32).background(Circle().fill(.white)) }
                            }
                        } else {
                            AppMark(size: 44, spinning: true)
                            ProgressCapsule(progress: nil).frame(width: 110)
                            (item.stage.map { Text(verbatim: $0) } ?? Text("בתור לייבוא…")).font(.app(12, .medium)).foregroundStyle(Color.ink2)
                        }
                    }
                }
            (item.url.flatMap { URL(string: $0)?.host?.replacingOccurrences(of: "www.", with: "") }.map { Text(verbatim: $0) } ?? Text("מייבא מתכון"))
                .font(.app(15, .semibold)).foregroundStyle(Color.ink).lineLimit(1).padding(.top, 8)
            Text("מחלץ…").font(.app(13)).foregroundStyle(Color.ink2).padding(.top, 2)
        }
    }
}

struct PendingRow: View {
    var item: PendingImport
    var body: some View {
        HStack(spacing: 12) {
            AppMark(size: 56, spinning: item.status != .failed)
            VStack(alignment: .leading, spacing: 3) {
                (item.status == .failed ? Text("הייבוא נכשל") : Text("מייבא מתכון…")).font(.app(15, .semibold))
                Text(item.error ?? item.stage ?? item.url ?? "").font(.app(13)).foregroundStyle(Color.ink2).lineLimit(1)
            }
            Spacer()
        }.padding(.vertical, 10)
    }
}

struct ProgressCapsule: View {
    var progress: Double?
    @State private var phase = 0.0
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.fill)
                if let p = progress {
                    Capsule().fill(Color.dark).frame(width: max(8, g.size.width * p))
                        .animation(.easeInOut(duration: 0.6), value: p)
                } else {
                    Capsule().fill(Color.dark).frame(width: g.size.width * 0.35)
                        .offset(x: (g.size.width * 0.65) * phase)
                }
            }
        }
        .frame(height: 6)
        .clipShape(Capsule())
        .onAppear { withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { phase = 1 } }
    }
}

struct FolderTile: View {
    @Environment(Store.self) private var store
    var folder: Folder
    var size: CGFloat?
    var body: some View {
        let rs = store.folderRecipes(folder)
        VStack(alignment: .leading, spacing: 6) {
            Collage(images: rs.prefix(4).map(\.image))
                .frame(width: size, height: size)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            Text(folder.name).font(.app(13, .medium)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                .frame(width: size, alignment: .leading)
            if size == nil { Text("\(rs.count) מתכונים").font(.app(12)).foregroundStyle(Color.ink2) }
        }
    }
}

struct Collage: View {
    var images: [String?]
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            if images.count >= 4 {
                VStack(spacing: 2) {
                    HStack(spacing: 2) { cell(0); cell(1) }
                    HStack(spacing: 2) { cell(2); cell(3) }
                }
            } else if images.count >= 2 {
                HStack(spacing: 2) { cell(0).frame(width: w * 0.6); cell(1) }
            } else if images.count == 1 {
                cell(0)
            } else {
                ZStack { Color.tint; Image(systemName: "folder").font(.system(size: 28, weight: .light)).foregroundStyle(Color.brand) }
                    .frame(width: w, height: h)
            }
        }
    }
    private func cell(_ i: Int) -> some View {
        Color.clear.overlay(StoredImage(name: images[i], maxPixel: 300)).clipped()
    }
}

struct NewFolderTile: View {
    var big = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 14).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).foregroundStyle(Color(hex: 0xCFCFD4))
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.tint.opacity(0.6)))
                    .overlay(Image(systemName: "plus").font(.system(size: 22, weight: .regular)).foregroundStyle(Color.ink))
                    .frame(width: big ? nil : 100, height: big ? nil : 100).aspectRatio(1, contentMode: .fit)
                Text("תיקייה חדשה").font(.app(13, .medium)).foregroundStyle(Color.ink)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Filter sheet

struct FilterSheet: View {
    @Binding var filters: Filters
    @Environment(\.dismiss) private var dismiss
    @Environment(Store.self) private var store
    private let times = [15, 30, 45, 60]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    group("מיון") {
                        FlowLayout(spacing: 8) {
                            ForEach(SortKey.allCases.filter { $0 != .pantry || !store.lib.pantry.isEmpty }) { k in
                                Button { filters.sort = k } label: { Chip(title: k.label, selected: filters.sort == k) }
                            }
                        }
                    }
                    group("זמן הכנה") {
                        FlowLayout(spacing: 8) {
                            Button { filters.maxTime = nil } label: { Chip(title: "כל זמן", selected: filters.maxTime == nil) }
                            ForEach(times, id: \.self) { t in
                                Button { filters.maxTime = t } label: { Chip(title: String(localized: "עד \(t) דק׳"), selected: filters.maxTime == t) }
                            }
                        }
                    }
                    group("תזונה") {
                        FlowLayout(spacing: 8) {
                            ForEach(NutriGoal.allCases, id: \.self) { g in
                                Button { if filters.goals.contains(g) { filters.goals.remove(g) } else { filters.goals.insert(g) } } label: {
                                    goalChip(g.label, selected: filters.goals.contains(g))
                                }
                            }
                            ForEach(nutriTags, id: \.self) { t in
                                Button { if filters.nutriTags.contains(t) { filters.nutriTags.remove(t) } else { filters.nutriTags.insert(t) } } label: {
                                    Chip(title: t, selected: filters.nutriTags.contains(t))
                                }
                            }
                        }
                    }
                    if sources.count > 1 {
                        group("מקור") {
                            FlowLayout(spacing: 8) {
                                Button { filters.source = nil } label: { Chip(title: "הכול", selected: filters.source == nil) }
                                ForEach(sources, id: \.self) { o in
                                    Button { filters.source = o } label: { goalChip(RecipeSource.label(o), selected: filters.source == o) }
                                }
                            }
                        }
                    }
                    group("שלמות") {
                        Toggle("רק מתכונים מלאים (כל הכמויות ידועות)", isOn: $filters.onlyComplete).font(.app(15)).tint(.brand)
                    }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button { filters = Filters(category: filters.category) } label: { CapsuleLabel(title: "איפוס", kind: .outline) }
                    Button { dismiss() } label: { CapsuleLabel(title: "הצגת תוצאות", kind: .dark) }
                }
                .padding(.horizontal, 20).padding(.vertical, 10).background(.white)
            }
            .navigationTitle("סינון ומיון").navigationBarTitleDisplayMode(.inline)
        }
    }
    private var sources: [String] {
        let order = ["import", "manual", "album", "osta"]
        let present = Set(store.recipes.map(\.origin))
        return order.filter(present.contains)
    }
    private func goalChip(_ t: LocalizedStringKey, selected: Bool) -> some View {
        Text(t).font(.app(14, selected ? .semibold : .medium)).lineLimit(1)
            .padding(.horizontal, 14).frame(height: 34)
            .foregroundStyle(selected ? Color.brand : Color.ink)
            .background(Capsule().fill(selected ? Color.pinkChip : Color.field))
    }
    private var nutriTags: [String] {
        var counts: [String: Int] = [:]
        for r in store.recipes { for t in r.nutrition?.tags_he ?? [] { counts[t, default: 0] += 1 } }
        return counts.filter { $0.value >= 2 }.sorted { $0.value > $1.value }.map(\.key)
    }
    private func group<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) { Text(LocalizedStringKey(title)).font(.app(17, .semibold)); c() }
    }
}

// MARK: - Pantry sheet ("מה יש לי בבית?")

struct PantrySheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var apply: () -> Void
    @State private var input = ""
    private var quick: [String] {
        ["egg", "chicken-breast", "rice", "pasta", "garlic", "onion", "tomato", "soy-sauce", "tofu", "mushrooms",
         "cheese-slice", "lemon", "coconut-milk", "sweet-potato", "zucchini", "carrot"].compactMap { Catalog.shared.byID[$0]?.name }
    }
    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("כתבו מה יש בבית, ואדרג את המתכונים לפי כמה מרכיבים כבר יש לכם ומה חסר.")
                        .font(.app(15)).foregroundStyle(Color.ink2)
                    HStack(spacing: 8) {
                        TextField("למשל: ביצים, פטריות, רוטב סויה", text: $input)
                            .font(.app(16)).padding(.horizontal, 16).frame(height: 46).background(Capsule().fill(Color.field))
                            .onSubmit(addInput)
                        Button(action: addInput) {
                            Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 42, height: 42).background(Circle().fill(Color.brand))
                        }
                    }
                    if !store.lib.pantry.isEmpty {
                        FlowLayout(spacing: 8) {
                            ForEach(store.lib.pantry, id: \.self) { t in
                                Button { store.lib.pantry.removeAll { $0 == t }; store.save() } label: {
                                    HStack(spacing: 6) {
                                        IngredientThumb(item: Catalog.shared.match(t), size: 24)
                                        Text(t).font(.app(14, .medium))
                                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                                    }
                                    .foregroundStyle(Color.ink).padding(.leading, 4).padding(.trailing, 12).frame(height: 34)
                                    .background(Capsule().fill(Color.pinkChip))
                                }
                            }
                        }
                    }
                    Text("הוספה מהירה").font(.app(15, .semibold)).padding(.top, 4)
                    FlowLayout(spacing: 8) {
                        ForEach(quick.filter { !store.lib.pantry.contains($0) }, id: \.self) { t in
                            Button { store.lib.pantry.append(t); store.save() } label: { Chip(title: t, icon: "plus") }
                        }
                    }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    if !store.lib.pantry.isEmpty {
                        Button { store.lib.pantry = []; store.save() } label: { CapsuleLabel(title: "ניקוי", kind: .outline) }
                    }
                    Button { apply(); dismiss() } label: { CapsuleLabel(title: "מה אפשר להכין?", kind: .dark) }
                        .disabled(store.lib.pantry.isEmpty).opacity(store.lib.pantry.isEmpty ? 0.4 : 1)
                }
                .padding(.horizontal, 20).padding(.vertical, 10).background(.white)
            }
            .navigationTitle("מה יש לי בבית?").navigationBarTitleDisplayMode(.inline)
        }
    }
    private func addInput() {
        let parts = input.split(whereSeparator: { ",،\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for p in parts where !store.lib.pantry.contains(p) { store.lib.pantry.append(p) }
        input = ""; store.save()
    }
}

// MARK: - Flow layout for chips

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > maxW, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxW), height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
}
