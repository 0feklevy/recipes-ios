import Foundation
import SwiftUI
import Observation

struct Library: Codable {
    var version = 1
    var recipes: [Recipe] = []
    var folders: [Folder] = []
    var grocery: [GroceryItem] = []
    var groceryRecipeIDs: [String] = []
    var plan: [PlanEntry] = []
    var pantry: [String] = []
    var unitSystem: UnitSystem = .original
    var seenOnboarding = false
    var recentSearches: [String] = []

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        recipes = try c.decodeIfPresent([Recipe].self, forKey: .recipes) ?? []
        folders = try c.decodeIfPresent([Folder].self, forKey: .folders) ?? []
        grocery = try c.decodeIfPresent([GroceryItem].self, forKey: .grocery) ?? []
        groceryRecipeIDs = try c.decodeIfPresent([String].self, forKey: .groceryRecipeIDs) ?? []
        plan = try c.decodeIfPresent([PlanEntry].self, forKey: .plan) ?? []
        pantry = try c.decodeIfPresent([String].self, forKey: .pantry) ?? []
        unitSystem = try c.decodeIfPresent(UnitSystem.self, forKey: .unitSystem) ?? .original
        seenOnboarding = try c.decodeIfPresent(Bool.self, forKey: .seenOnboarding) ?? false
        recentSearches = try c.decodeIfPresent([String].self, forKey: .recentSearches) ?? []
    }
}

@MainActor
@Observable
final class Store {
    var lib = Library()
    var queue: [PendingImport] = []
    var toast: String?
    private var saveTask: Task<Void, Never>?
    private var processing = Set<String>()

    init(demo: Bool = false) {
        let fm = FileManager.default
        if !demo, let l = Container.read(Library.self, from: Container.library) {
            lib = l
        } else if !demo, fm.fileExists(atPath: Container.library.path) {
            // The file exists but could not be decoded: keep it aside (never delete) and start fresh.
            let stamp = Int(Date().timeIntervalSince1970)
            let dest = Container.root.appendingPathComponent("library.corrupt-\(stamp).json")
            try? fm.moveItem(at: Container.library, to: dest)
            lib = Library()
            lib.seenOnboarding = true
            saveNow()
            showToast("הספרייה לא נקראה. שמרתי עותק של הקובץ ופתחתי ספרייה ריקה.")
        } else {
            lib = Library()
            if demo {
                // CI screenshots: SIMCTL_CHILD_SAVR_BACKUP points at a backup / seed pack on the host.
                if let p = ProcessInfo.processInfo.environment["SAVR_BACKUP"],
                   let d = try? Data(contentsOf: URL(fileURLWithPath: p)), let l = try? Backup.read(d) {
                    lib = l
                }
                lib.seenOnboarding = !ProcessInfo.processInfo.arguments.contains("onboarding")
                Self.fillDemo(&lib)
            } else {
                saveNow()
            }
        }
        refreshFromShared()
    }

    // MARK: persistence

    func save() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }
    func saveNow() { Container.write(lib, to: Container.library) }

    nonisolated static func autoFolders(_ rs: [Recipe]) -> [Folder] {
        let groups: [(String, (Recipe) -> Bool)] = [
            ("מרקים מנחמים", { $0.category == "מרקים" }),
            ("עתירי חלבון", { $0.nutrition?.tags_he?.contains("עתיר חלבון") == true }),
            ("מהיר, עד 30 דק׳", { ($0.totalMinutes ?? 999) <= 30 }),
            ("מאסיה", { r in ["אסייתי", "סיני", "קוריאני", "יפני", "תאילנדי", "וייטנאמי"].contains { t in r.tags.contains { $0.contains(t) } } }),
            ("מ-Osta", { $0.origin == "osta" }),
        ]
        return groups.compactMap { name, f in
            let ids = rs.filter { $0.isRecipe && f($0) }.map(\.id)
            return ids.count >= 2 ? Folder(name: name, recipeIDs: ids) : nil
        }
    }

    static func fillDemo(_ lib: inout Library) {
        let rs = lib.recipes.filter { $0.isRecipe && $0.completeness == "full" }
        if let r = rs.first {
            for line in r.ingredients.prefix(6) { lib.grocery.append(Store.groceryItem(line, recipeID: r.id)) }
            lib.groceryRecipeIDs = [r.id]
            lib.grocery[0].checked = true
        }
        let cal = Calendar.current
        for (i, r) in rs.prefix(5).enumerated() {
            let day = cal.date(byAdding: .day, value: i, to: .now)!
            lib.plan.append(PlanEntry(day: Store.dayKey(day), meal: "ערב", recipeID: r.id))
        }
        lib.pantry = ["ביצים", "רוטב סויה", "שום", "אורז"]
    }

    // MARK: recipes

    var recipes: [Recipe] { lib.recipes }
    func recipe(_ id: String) -> Recipe? { lib.recipes.first { $0.id == id } }
    func binding(_ id: String) -> Binding<Recipe>? {
        guard lib.recipes.contains(where: { $0.id == id }) else { return nil }
        return Binding(get: { self.recipe(id) ?? Recipe(title: "") },
                       set: { new in self.update(new) })
    }
    func update(_ r: Recipe) {
        if let i = lib.recipes.firstIndex(where: { $0.id == r.id }) { lib.recipes[i] = r } else { lib.recipes.insert(r, at: 0) }
        save()
    }
    func add(_ r: Recipe) { lib.recipes.insert(r, at: 0); save() }
    func delete(_ id: String) {
        let gone = lib.recipes.first { $0.id == id }
        lib.recipes.removeAll { $0.id == id }
        // Remove the recipe's media unless another recipe still uses the same file.
        let used = Set(lib.recipes.flatMap { [$0.image, $0.avatar] }.compactMap { $0 })
        for name in [gone?.image, gone?.avatar].compactMap({ $0 }) where !used.contains(name) {
            if let u = Container.mediaURL(name) { try? FileManager.default.removeItem(at: u) }
        }
        for i in lib.folders.indices { lib.folders[i].recipeIDs.removeAll { $0 == id } }
        lib.plan.removeAll { $0.recipeID == id }
        lib.groceryRecipeIDs.removeAll { $0 == id }
        save()
    }

    // MARK: folders

    func createFolder(_ name: String, with ids: [String] = []) -> Folder {
        let f = Folder(name: name, recipeIDs: ids); lib.folders.insert(f, at: 0); save(); return f
    }
    func toggle(_ recipeID: String, in folderID: String) {
        guard let i = lib.folders.firstIndex(where: { $0.id == folderID }) else { return }
        if let j = lib.folders[i].recipeIDs.firstIndex(of: recipeID) { lib.folders[i].recipeIDs.remove(at: j) }
        else { lib.folders[i].recipeIDs.insert(recipeID, at: 0) }
        save()
    }
    func folderRecipes(_ f: Folder) -> [Recipe] { f.recipeIDs.compactMap(recipe) }

    // MARK: grocery

    static func groceryItem(_ line: String, recipeID: String?, factor: Double = 1) -> GroceryItem {
        let p = IngredientLine(line)
        let cat = Catalog.shared.match(line)
        let q = Quantity.render(p, factor: factor, system: .original).qty
        var name = p.name
        if let r = name.range(of: "\\s*\\(.*\\)", options: .regularExpression) { name.removeSubrange(r) }
        return GroceryItem(text: [q, name].compactMap { $0 }.joined(separator: " "), name: name, quantity: q,
                           aisle: cat?.aisle ?? "other", ingredientID: cat?.id, recipeID: recipeID)
    }

    func addToGrocery(lines: [String], recipeID: String?, factor: Double = 1) {
        for l in lines { lib.grocery.append(Self.groceryItem(l, recipeID: recipeID, factor: factor)) }
        if let id = recipeID, !lib.groceryRecipeIDs.contains(id) { lib.groceryRecipeIDs.insert(id, at: 0) }
        save()
        showToast(lines.count == 1 ? "נוסף לרשימת הקניות" : "\(lines.count) פריטים נוספו לרשימת הקניות")
    }

    // MARK: planner

    nonisolated(unsafe) static let dayFormatter: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f }()
    nonisolated static func dayKey(_ d: Date) -> String { dayFormatter.string(from: d) }
    func plan(on day: Date) -> [PlanEntry] { lib.plan.filter { $0.day == Self.dayKey(day) } }
    func addToPlan(_ recipeID: String, day: Date, meal: String) {
        lib.plan.append(PlanEntry(day: Self.dayKey(day), meal: meal, recipeID: recipeID)); save()
        showToast("נוסף לתכנון הארוחות")
    }

    // MARK: toast

    func showToast(_ res: LocalizedStringResource) {
        let s = String(localized: res)
        withAnimation(.spring(duration: 0.35)) { toast = s }
        Task { try? await Task.sleep(nanoseconds: 2_200_000_000); withAnimation { if toast == s { toast = nil } } }
    }

    // MARK: imports

    func refreshFromShared() {
        let arrived = Container.drainInbox()
        var known = Set(lib.recipes.map(\.id))
        for r in arrived.reversed() where !known.contains(r.id) { lib.recipes.insert(r, at: 0); known.insert(r.id) }
        if !arrived.isEmpty { save() }
        queue = Container.loadQueue().filter { $0.status != .done }
    }

    func enqueue(_ item: PendingImport) {
        Container.enqueue(item)
        refreshFromShared()
        processQueue()
    }

    func retry(_ id: String) {
        Container.updateQueue { q in
            if let i = q.firstIndex(where: { $0.id == id }) { q[i].status = .queued; q[i].error = nil; q[i].leaseUntil = nil; q[i].leaseOwner = nil }
        }
        refreshFromShared(); processQueue()
    }

    func dismiss(_ id: String) {
        Container.updateQueue { $0.removeAll { $0.id == id } }
        refreshFromShared()
    }

    /// Runs queued imports (from the share extension or in-app). A lease stops the extension and app racing on one item;
    /// the claim is a compare-and-set inside one coordinated queue write.
    func processQueue() {
        refreshFromShared()
        for item in queue where (item.status == .queued || item.status == .working) && !processing.contains(item.id) {
            var claimed = false
            Container.updateQueue { q in
                guard let i = q.firstIndex(where: { $0.id == item.id }) else { return }
                let now = Date()
                let expired = q[i].status == .working && (q[i].leaseUntil ?? .distantPast) < now
                if q[i].status == .queued || expired {
                    q[i].status = .working
                    q[i].leaseUntil = now.addingTimeInterval(600)
                    q[i].leaseOwner = "app"
                    claimed = true
                }
            }
            guard claimed else { continue }
            processing.insert(item.id)
            Task { await run(item) }
        }
        refreshFromShared()
    }

    private func run(_ item: PendingImport) async {
        let id = item.id
        do {
            let r = try await Importer.run(item) { stage, _ in
                Task { @MainActor in
                    Container.updateQueue { q in
                        if let i = q.firstIndex(where: { $0.id == id }) {
                            q[i].stage = stage
                            if q[i].leaseOwner == "app" { q[i].leaseUntil = Date().addingTimeInterval(600) }
                        }
                    }
                    self.refreshFromShared()
                }
            }
            // Drop the result if the item was dismissed or taken over by the extension meanwhile.
            var mine = false
            Container.updateQueue { q in
                if let i = q.firstIndex(where: { $0.id == id }) { mine = Container.holdsLease(q[i], owner: "app") }
            }
            if mine {
                add(r)
                saveNow()
                Container.updateQueue { q in q.removeAll { $0.id == id } }
                showToast("המתכון נשמר: \(r.title)")
                lastImported = r.id
            }
        } catch {
            Container.updateQueue { q in
                if let i = q.firstIndex(where: { $0.id == id }), q[i].leaseOwner == "app" {
                    q[i].status = .failed; q[i].error = error.localizedDescription; q[i].leaseUntil = nil; q[i].leaseOwner = nil
                }
            }
        }
        processing.remove(id)
        refreshFromShared()
    }

    var lastImported: String?
}
