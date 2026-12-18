import Foundation

// MARK: - Recipe

struct Nutrition: Codable, Hashable {
    struct PerServing: Codable, Hashable {
        var kcal: Double?
        var kcal_low: Double?
        var kcal_high: Double?
        var protein_g: Double?
        var carbs_g: Double?
        var fat_g: Double?
        var fiber_g: Double?
        var sugar_g: Double?
        var sodium_mg: Double?
    }
    var servings_used: Double?
    var per_serving: PerServing?
    var total_kcal: Double?
    var health_score: Double?
    var health_rationale_he: String?
    var tags_he: [String]?
    var allergens_he: [String]?
    var difficulty: String?
    var est_total_time_minutes: Double?
    var confidence: String?
    var assumptions_he: String?
    var source_stated: Bool?
}

struct Recipe: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var titleOriginal: String?
    var author: String?
    var permalink: String?
    var externalURL: String?
    var category: String
    var tags: [String]
    var timeMinutes: Int?
    var prepMinutes: Int?
    var cookMinutes: Int?
    var servings: String?
    var ingredients: [String]
    var steps: [String]
    var notes: String?
    var missing: String?
    var summary: String?
    var completeness: String      // full / partial / link_only / not_recipe
    var isRecipe: Bool
    var origin: String            // album / osta / import / manual
    var image: String?            // file name: media/<x>.jpg (bundle seed or container)
    var avatar: String?
    var nutrition: Nutrition?
    var createdAt: Date
    var rating: Int?
    var favorite: Bool
    var cookedCount: Int
    var lastCooked: Date?
    var personalNote: String?
    var substitutions: RecipeSubstitutions?   // recipe-aware swaps from Claude, cached

    init(id: String = UUID().uuidString, title: String, titleOriginal: String? = nil, author: String? = nil,
         permalink: String? = nil, externalURL: String? = nil, category: String = "אחר", tags: [String] = [],
         timeMinutes: Int? = nil, prepMinutes: Int? = nil, cookMinutes: Int? = nil, servings: String? = nil,
         ingredients: [String] = [], steps: [String] = [], notes: String? = nil, missing: String? = nil,
         summary: String? = nil, completeness: String = "full", isRecipe: Bool = true, origin: String = "manual",
         image: String? = nil, avatar: String? = nil, nutrition: Nutrition? = nil, createdAt: Date = .now) {
        self.id = id; self.title = title; self.titleOriginal = titleOriginal; self.author = author
        self.permalink = permalink; self.externalURL = externalURL; self.category = category; self.tags = tags
        self.timeMinutes = timeMinutes; self.prepMinutes = prepMinutes; self.cookMinutes = cookMinutes
        self.servings = servings; self.ingredients = ingredients; self.steps = steps; self.notes = notes
        self.missing = missing; self.summary = summary; self.completeness = completeness; self.isRecipe = isRecipe
        self.origin = origin; self.image = image; self.avatar = avatar; self.nutrition = nutrition
        self.createdAt = createdAt; self.rating = nil; self.favorite = false; self.cookedCount = 0
    }

    // Tolerant decoding: any missing key falls back to its default, so older / partial files still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        titleOriginal = try c.decodeIfPresent(String.self, forKey: .titleOriginal)
        author = try c.decodeIfPresent(String.self, forKey: .author)
        permalink = try c.decodeIfPresent(String.self, forKey: .permalink)
        externalURL = try c.decodeIfPresent(String.self, forKey: .externalURL)
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? "אחר"
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        timeMinutes = try c.decodeIfPresent(Int.self, forKey: .timeMinutes)
        prepMinutes = try c.decodeIfPresent(Int.self, forKey: .prepMinutes)
        cookMinutes = try c.decodeIfPresent(Int.self, forKey: .cookMinutes)
        servings = try c.decodeIfPresent(String.self, forKey: .servings)
        ingredients = try c.decodeIfPresent([String].self, forKey: .ingredients) ?? []
        steps = try c.decodeIfPresent([String].self, forKey: .steps) ?? []
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        missing = try c.decodeIfPresent(String.self, forKey: .missing)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        completeness = try c.decodeIfPresent(String.self, forKey: .completeness) ?? "full"
        isRecipe = try c.decodeIfPresent(Bool.self, forKey: .isRecipe) ?? true
        origin = try c.decodeIfPresent(String.self, forKey: .origin) ?? "manual"
        image = try c.decodeIfPresent(String.self, forKey: .image)
        avatar = try c.decodeIfPresent(String.self, forKey: .avatar)
        nutrition = try c.decodeIfPresent(Nutrition.self, forKey: .nutrition)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
        rating = try c.decodeIfPresent(Int.self, forKey: .rating)
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        cookedCount = try c.decodeIfPresent(Int.self, forKey: .cookedCount) ?? 0
        lastCooked = try c.decodeIfPresent(Date.self, forKey: .lastCooked)
        personalNote = try c.decodeIfPresent(String.self, forKey: .personalNote)
        substitutions = try c.decodeIfPresent(RecipeSubstitutions.self, forKey: .substitutions)
    }

    /// Number of servings as a number, parsed from "4 מנות", "2-3", nil if unknown.
    var baseServings: Double? {
        if let s = servings, let n = Self.firstNumber(in: s), n > 0 { return n }
        if let n = nutrition?.servings_used, n > 0 { return n }
        return nil
    }

    var totalMinutes: Int? {
        if let t = timeMinutes { return t }
        if let p = prepMinutes, let c = cookMinutes { return p + c }
        if let e = nutrition?.est_total_time_minutes { return Int(e) }
        return prepMinutes ?? cookMinutes
    }

    static func firstNumber(in s: String) -> Double? {
        let scanner = s.replacingOccurrences(of: "–", with: "-")
        var digits = ""
        for ch in scanner {
            if ch.isNumber || (ch == "." && !digits.isEmpty) { digits.append(ch) }
            else if !digits.isEmpty { break }
        }
        return Double(digits)
    }
}

// MARK: - Seed decoding (snake_case JSON from the extraction run)

struct SeedRecipe: Decodable {
    var id: String
    var is_recipe: Bool?
    var title_he: String
    var title_original: String?
    var author: String?
    var permalink: String?
    var external_recipe_url: String?
    var category: String?
    var tags: [String]?
    var time_minutes: Int?
    var servings: String?
    var ingredients: [String]?
    var steps: [String]?
    var notes: String?
    var missing: String?
    var completeness: String?
    var origin: String?
    var image: String?
    var avatar: String?
    var nutrition: Nutrition?

    func recipe(order: Int) -> Recipe {
        var r = Recipe(id: id, title: title_he, titleOriginal: title_original, author: author,
                       permalink: permalink, externalURL: external_recipe_url, category: category ?? "אחר",
                       tags: tags ?? [], timeMinutes: time_minutes, servings: servings,
                       ingredients: ingredients ?? [], steps: steps ?? [], notes: notes, missing: missing,
                       completeness: completeness ?? "partial", isRecipe: is_recipe ?? (completeness != "not_recipe"),
                       origin: origin ?? "album", image: image, avatar: avatar, nutrition: nutrition,
                       createdAt: Date(timeIntervalSince1970: 1_780_000_000 - Double(order) * 3600))
        if completeness == "not_recipe" { r.isRecipe = false }
        return r
    }
}

// MARK: - Folders, grocery, planner

struct Folder: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var recipeIDs: [String] = []
    var createdAt: Date = .now

    init(id: String = UUID().uuidString, name: String, recipeIDs: [String] = [], createdAt: Date = .now) {
        self.id = id; self.name = name; self.recipeIDs = recipeIDs; self.createdAt = createdAt
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        recipeIDs = try c.decodeIfPresent([String].self, forKey: .recipeIDs) ?? []
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
    }
}

struct GroceryItem: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var text: String            // full line, e.g. "2 כוסות קמח"
    var name: String            // name without quantity
    var quantity: String?       // "2 כוסות"
    var aisle: String
    var ingredientID: String?
    var recipeID: String?
    var checked: Bool = false
    var addedAt: Date = .now

    init(id: String = UUID().uuidString, text: String, name: String, quantity: String? = nil, aisle: String,
         ingredientID: String? = nil, recipeID: String? = nil, checked: Bool = false, addedAt: Date = .now) {
        self.id = id; self.text = text; self.name = name; self.quantity = quantity; self.aisle = aisle
        self.ingredientID = ingredientID; self.recipeID = recipeID; self.checked = checked; self.addedAt = addedAt
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? text
        quantity = try c.decodeIfPresent(String.self, forKey: .quantity)
        aisle = try c.decodeIfPresent(String.self, forKey: .aisle) ?? "other"
        ingredientID = try c.decodeIfPresent(String.self, forKey: .ingredientID)
        recipeID = try c.decodeIfPresent(String.self, forKey: .recipeID)
        checked = try c.decodeIfPresent(Bool.self, forKey: .checked) ?? false
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? .now
    }
}

struct PlanEntry: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var day: String             // yyyy-MM-dd
    var meal: String            // בוקר / צהריים / ערב
    var recipeID: String

    init(id: String = UUID().uuidString, day: String, meal: String, recipeID: String) {
        self.id = id; self.day = day; self.meal = meal; self.recipeID = recipeID
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        day = try c.decodeIfPresent(String.self, forKey: .day) ?? ""
        meal = try c.decodeIfPresent(String.self, forKey: .meal) ?? "ערב"
        recipeID = try c.decodeIfPresent(String.self, forKey: .recipeID) ?? ""
    }
}

// MARK: - Import queue (written by the share extension, processed by app or extension)

struct PendingImport: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case url, text, images }
    enum Status: String, Codable { case queued, working, failed, done }
    var id: String = UUID().uuidString
    var kind: Kind
    var url: String?
    var text: String?
    var imageFiles: [String] = []   // file names in container/inbox-images
    var status: Status = .queued
    var stage: String?
    var error: String?
    var resultRecipeID: String?
    var createdAt: Date = .now
    var leaseUntil: Date?
    var previewImage: String?       // thumbnail fetched early, for the placeholder card
    var previewTitle: String?
    var leaseOwner: String?         // "app" or "ext": who holds the lease

    init(id: String = UUID().uuidString, kind: Kind, url: String? = nil, text: String? = nil, imageFiles: [String] = []) {
        self.id = id; self.kind = kind; self.url = url; self.text = text; self.imageFiles = imageFiles
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .text
        url = try c.decodeIfPresent(String.self, forKey: .url)
        text = try c.decodeIfPresent(String.self, forKey: .text)
        imageFiles = try c.decodeIfPresent([String].self, forKey: .imageFiles) ?? []
        status = try c.decodeIfPresent(Status.self, forKey: .status) ?? .queued
        stage = try c.decodeIfPresent(String.self, forKey: .stage)
        error = try c.decodeIfPresent(String.self, forKey: .error)
        resultRecipeID = try c.decodeIfPresent(String.self, forKey: .resultRecipeID)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now
        leaseUntil = try c.decodeIfPresent(Date.self, forKey: .leaseUntil)
        previewImage = try c.decodeIfPresent(String.self, forKey: .previewImage)
        previewTitle = try c.decodeIfPresent(String.self, forKey: .previewTitle)
        leaseOwner = try c.decodeIfPresent(String.self, forKey: .leaseOwner)
    }
}
