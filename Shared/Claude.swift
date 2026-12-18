import Foundation

/// Raw-HTTP client for the Claude Messages API (Swift has no official SDK).
enum Claude {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let categories = ["מרקים", "עיקריות", "סלטים", "תוספות", "מאפים וקינוחים", "ארוחות בוקר", "משקאות", "אחר"]

    // MARK: request plumbing

    private static let fallbackModels = ["claude-opus-5-5", "claude-sonnet-5-5", "claude-fable-5-2", "claude-opus-5"]

    /// Sends one Messages API request (model, headers and fallbacks are added here) and returns the parsed response.
    private static func post(_ extra: [String: Any], key: String) async throws -> [String: Any] {
        var body = extra
        body["model"] = SharedSettings.model
        let useFallback = fallbackModels.contains(SharedSettings.model)
        if useFallback { body["fallbacks"] = "default" }
        var req = URLRequest(url: endpoint, timeoutInterval: 600)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if useFallback { req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta") }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) }
        catch { throw ImportError.network(error.localizedDescription) }
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 {
            let msg = ((obj["error"] as? [String: Any])?["message"] as? String) ?? "HTTP \(h.statusCode)"
            throw ImportError.api(msg)
        }
        return obj
    }

    private static func text(of obj: [String: Any]) -> String {
        (obj["content"] as? [[String: Any]] ?? [])
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
    }

    /// Structured-output call (JSON schema, no tools: structured outputs cannot be combined with citations).
    static func call(key: String, system: String, content: [[String: Any]], schema: [String: Any],
                     effort: String = "medium") async throws -> [String: Any] {
        let obj = try await post([
            "max_tokens": 16000,
            "system": system,
            "messages": [["role": "user", "content": content]],
            "output_config": ["effort": effort, "format": ["type": "json_schema", "schema": schema]],
        ], key: key)
        switch obj["stop_reason"] as? String {
        case "refusal": throw ImportError.api(String(localized: "הבקשה נדחתה"))
        case "max_tokens": throw ImportError.truncated
        default: break
        }
        guard let jd = text(of: obj).data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: jd) as? [String: Any] else { throw ImportError.parse }
        return json
    }

    /// Web research call: web search + fetch, no output format. Returns the plain text of every text block.
    static func research(key: String, system: String, content: [[String: Any]]) async throws -> String {
        var messages: [[String: Any]] = [["role": "user", "content": content]]
        var collected: [String] = []
        for _ in 0..<3 {
            let obj = try await post([
                "max_tokens": 16000,
                "system": system,
                "messages": messages,
                "output_config": ["effort": "medium"],
                "tools": [
                    ["type": "web_search_20260318", "name": "web_search", "max_uses": 3],
                    ["type": "web_fetch_20260318", "name": "web_fetch", "max_uses": 3],
                ],
            ], key: key)
            let t = text(of: obj)
            if !t.isEmpty { collected.append(t) }
            guard (obj["stop_reason"] as? String) == "pause_turn", let blocks = obj["content"] as? [[String: Any]] else { break }
            messages.append(["role": "assistant", "content": blocks])
        }
        return collected.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func imageBlock(_ data: Data) -> [String: Any] {
        let small = Importer.downscale(data, max: 1280)
        return ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": small.base64EncodedString()]]
    }

    // MARK: recipe extraction

    static var extractSystem: String { AppLang.isHebrew ? extractSystemHe : extractSystemEn }

    static let extractSystemHe = """
    You turn a social-media food post (or a recipe page, screenshot or pasted text) into a complete, faithful recipe in natural Hebrew for an Israeli home cook.

    Sources, in order of trust: the creator's own recipe page or JSON-LD, the caption, text visible in the image, then (only if web search is available and the caption is incomplete or says "recipe in bio / comment X") a search for the creator's own published version of this exact recipe. Never invent quantities: when an amount is not stated anywhere, write the ingredient with "(כמות לא צוינה)" and list it in `missing`. Keep original metric/imperial units as written, translated to Hebrew unit words (כוס, כף, כפית, גרם, מ״ל, אונקיות, פאונד), and keep oven temperatures with their scale.

    Ingredients: one line per ingredient, quantity first ("2 כפות רוטב סויה"). Use `group` for sub-lists ("לרוטב", "למרינדה", "להגשה"). Steps: clear imperative Hebrew, one action-group per step, include times and heat levels. `summary_he`: one or two appetizing sentences. `completeness`: full when every ingredient has an amount and the method is clear; partial when something is missing; link_only when the post only points elsewhere and nothing could be recovered; not_recipe when the post is not a recipe.

    Nutrition: estimate per serving from the ingredients (state the servings you assumed), give a calorie range, health score 1-10 with a one-line Hebrew rationale, Hebrew tags such as "עתיר חלבון", "דל פחמימה", "טבעוני", "ללא גלוטן", allergens, difficulty, and your confidence.

    For each ingredient also return `catalog_id`: the best match from this catalog of base ingredients (id=Hebrew name), or null when nothing fits: \(Catalog.shared.promptList)
    """

    static let extractSystemEn = """
    You turn a social-media food post (or a recipe page, screenshot or pasted text) into a complete, faithful recipe in natural English for a home cook. Fields named *_he hold the English text (the names are historical).

    Sources, in order of trust: the creator's own recipe page or JSON-LD, the caption, text visible in the image, then (only if web search is available and the caption is incomplete or says "recipe in bio / comment X") a search for the creator's own published version of this exact recipe. Never invent quantities: when an amount is not stated anywhere, write the ingredient with "(amount not stated)" and list it in `missing`. Keep original metric/imperial units as written (cup, tbsp, tsp, g, ml, oz, lb), and keep oven temperatures with their scale.

    Ingredients: one line per ingredient, quantity first ("2 tbsp soy sauce"). Use `group` for sub-lists ("For the sauce", "For serving"). Steps: clear imperative English, one action-group per step, include times and heat levels. `summary_he`: one or two appetizing sentences. `completeness`: full when every ingredient has an amount and the method is clear; partial when something is missing; link_only when the post only points elsewhere and nothing could be recovered; not_recipe when the post is not a recipe. `category` must be one of the Hebrew category values in the schema.

    Nutrition: estimate per serving from the ingredients (state the servings you assumed), give a calorie range, health score 1-10 with a one-line rationale, tags such as "High protein", "Low carb", "Vegan", "Gluten free", allergens, difficulty, and your confidence.

    For each ingredient also return `catalog_id`: the best match from this catalog of base ingredients (id=English name), or null when nothing fits: \(Catalog.shared.promptListEn)
    """

    static var extractSchema: [String: Any] {
        func s(_ d: String? = nil) -> [String: Any] { d == nil ? ["type": "string"] : ["type": "string", "description": d!] }
        let ns: [String: Any] = ["type": ["string", "null"]]
        let ni: [String: Any] = ["type": ["integer", "null"]]
        let num: [String: Any] = ["type": "number"]
        let arr: [String: Any] = ["type": "array", "items": ["type": "string"]]
        let ingredient: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "properties": ["group": ns, "text": s(), "catalog_id": ns],
            "required": ["group", "text", "catalog_id"],
        ]
        let nutrition: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "properties": [
                "servings_used": num, "kcal": num, "kcal_low": num, "kcal_high": num, "protein_g": num, "carbs_g": num,
                "fat_g": num, "fiber_g": num, "sugar_g": num, "sodium_mg": num, "health_score": num,
                "health_rationale_he": s(), "tags_he": arr, "allergens_he": arr,
                "difficulty": ["type": "string", "enum": ["קל", "בינוני", "מאתגר"]],
                "confidence": ["type": "string", "enum": ["low", "medium", "high"]],
                "assumptions_he": s(),
            ],
            "required": ["servings_used", "kcal", "kcal_low", "kcal_high", "protein_g", "carbs_g", "fat_g", "fiber_g",
                         "sugar_g", "sodium_mg", "health_score", "health_rationale_he", "tags_he", "allergens_he",
                         "difficulty", "confidence", "assumptions_he"],
        ]
        return [
            "type": "object", "additionalProperties": false,
            "properties": [
                "is_recipe": ["type": "boolean"], "not_recipe_reason": ns,
                "title_he": s(), "title_original": ns, "summary_he": s(),
                "category": ["type": "string", "enum": categories],
                "tags": arr, "prep_minutes": ni, "cook_minutes": ni, "total_minutes": ni, "servings": ns,
                "ingredients": ["type": "array", "items": ingredient], "steps": arr,
                "notes": ns, "missing": ns,
                "completeness": ["type": "string", "enum": ["full", "partial", "link_only", "not_recipe"]],
                "external_recipe_url": ns, "author": ns, "nutrition": nutrition,
            ],
            "required": ["is_recipe", "not_recipe_reason", "title_he", "title_original", "summary_he", "category", "tags",
                         "prep_minutes", "cook_minutes", "total_minutes", "servings", "ingredients", "steps", "notes",
                         "missing", "completeness", "external_recipe_url", "author", "nutrition"],
        ]
    }

    struct Draft {
        var json: [String: Any]
        func recipe(source: SourceMaterial) -> Recipe {
            func str(_ k: String) -> String? { (json[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
            func int(_ k: String) -> Int? { json[k] as? Int ?? (json[k] as? Double).map { Int($0) } }
            let ings: [String] = (json["ingredients"] as? [[String: Any]] ?? []).compactMap { i in
                guard let t = i["text"] as? String, !t.isEmpty else { return nil }
                if let g = i["group"] as? String, !g.isEmpty { return "\(g): \(t)" }
                return t
            }
            var nutrition: Nutrition?
            if let n = json["nutrition"] as? [String: Any], let d = try? JSONSerialization.data(withJSONObject: n) {
                var flat = n
                let perKeys = ["kcal", "kcal_low", "kcal_high", "protein_g", "carbs_g", "fat_g", "fiber_g", "sugar_g", "sodium_mg"]
                var per: [String: Any] = [:]
                for k in perKeys { per[k] = n[k]; flat.removeValue(forKey: k) }
                flat["per_serving"] = per
                if let kc = n["kcal"] as? Double, let sv = n["servings_used"] as? Double { flat["total_kcal"] = kc * sv }
                flat["source_stated"] = false
                if let fd = try? JSONSerialization.data(withJSONObject: flat) { nutrition = try? JSONDecoder().decode(Nutrition.self, from: fd) }
                _ = d
            }
            let complete = str("completeness") ?? "partial"
            var r = Recipe(title: str("title_he") ?? source.pageTitle ?? String(localized: "מתכון חדש"),
                           titleOriginal: str("title_original"),
                           author: source.author ?? str("author"),
                           permalink: source.url?.absoluteString,
                           externalURL: str("external_recipe_url") ?? source.externalURL?.absoluteString,
                           category: str("category") ?? "אחר",
                           tags: json["tags"] as? [String] ?? [],
                           timeMinutes: int("total_minutes"), prepMinutes: int("prep_minutes"), cookMinutes: int("cook_minutes"),
                           servings: str("servings"), ingredients: ings, steps: json["steps"] as? [String] ?? [],
                           notes: str("notes"), missing: str("missing"), summary: str("summary_he"),
                           completeness: complete, isRecipe: (json["is_recipe"] as? Bool ?? true) && complete != "not_recipe",
                           origin: "import", nutrition: nutrition)
            if !r.isRecipe, let why = str("not_recipe_reason") { r.notes = why }
            return r
        }
    }

    static let researchSystem = """
    You research food posts. Given a social-media post or recipe page, find the creator's own full published recipe for this exact dish using web search and fetch. Answer in plain text only: the full ingredient list with amounts, the method steps, and the source URL. If you cannot find it, answer exactly NOT_FOUND.
    """
    static let researchAsk = "Find the creator's full published recipe for the post above (ingredients with amounts, steps, source URL)."

    /// True when the first pass is incomplete, so a web lookup could improve it.
    static func needsResearch(_ json: [String: Any]) -> Bool {
        let c = json["completeness"] as? String
        if c == "partial" || c == "link_only" { return true }
        if let m = json["missing"] as? String, !m.isEmpty { return true }
        let lines = (json["ingredients"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
        return lines.contains { $0.contains("כמות לא צוינה") || $0.contains("amount not stated") }
    }

    static func extract(_ src: SourceMaterial, key: String, progress: @escaping Importer.Progress) async throws -> Draft {
        var parts: [String] = []
        if let u = src.url { parts.append("Post URL (\(src.platform)): \(u.absoluteString)") }
        if let a = src.author { parts.append("Creator: @\(a)") }
        if let t = src.pageTitle { parts.append("Page title: \(t)") }
        if let c = src.caption, !c.isEmpty { parts.append("Caption / text:\n\(c)") }
        if let e = src.externalURL { parts.append("Link in caption: \(e.absoluteString)") }
        if let j = src.jsonLD { parts.append("Recipe JSON-LD from the creator's page:\n\(j)") }
        if let p = src.pageText { parts.append("Page text:\n\(p)") }
        if parts.isEmpty && src.extraImages.isEmpty { throw ImportError.notRecipe(String(localized: "לא הצלחתי לקרוא את התוכן.")) }
        parts.append("Return the recipe as JSON matching the schema.")

        var content: [[String: Any]] = []
        if let img = src.imageData { content.append(imageBlock(img)) }
        for img in src.extraImages.prefix(4) { content.append(imageBlock(img)) }
        content.append(["type": "text", "text": parts.joined(separator: "\n\n")])

        let ticker = Task {
            let msgs = [String(localized: "מזהה מרכיבים…"), String(localized: "מסדר את המרכיבים…"), String(localized: "מסדר שלבים…"), String(localized: "מחשב ערכים תזונתיים…"), String(localized: "כמעט מוכן…")]
            for (i, m) in msgs.enumerated() {
                try await Task.sleep(nanoseconds: 4_000_000_000)
                progress(m, 0.5 + Double(i) * 0.08)
            }
        }
        defer { ticker.cancel() }
        var json = try await call(key: key, system: extractSystem, content: content, schema: extractSchema)
        if (json["is_recipe"] as? Bool) == false {
            throw ImportError.notRecipe((json["not_recipe_reason"] as? String) ?? "")
        }
        if SharedSettings.webSearch, src.platform != "photo", needsResearch(json) {
            // Research is best effort: any failure keeps the first result.
            var ask = content
            ask.append(["type": "text", "text": researchAsk])
            if let notes = try? await research(key: key, system: researchSystem, content: ask),
               !notes.isEmpty, !notes.contains("NOT_FOUND") {
                var again = content
                again.append(["type": "text", "text": "Research notes from the web (the creator's own published recipe; trust the quantities here over guesses):\n\(notes)"])
                if let better = try? await call(key: key, system: extractSystem, content: again, schema: extractSchema),
                   (better["is_recipe"] as? Bool) != false {
                    json = better
                }
            }
        }
        return Draft(json: json)
    }

    // MARK: recipe-aware substitutions

    static var subsSystem: String { subsSystemBase + (AppLang.isHebrew ? subsHe : subsEn) }

    static let subsHe = """
     Give exact amounts for the recipe as written ("¾ כוס יוגורט יווני 5% במקום 1 כוס שמנת"), a short how-to, and an honest one-line note on what changes. For `benefit`, quantify when you can ("כ־120 קק״ל פחות למנה"). Skip water, salt and pepper unless a swap is really useful. Write natural, concise Hebrew.
    """

    static let subsEn = """
     Give exact amounts for the recipe as written ("¾ cup Greek yogurt instead of 1 cup cream"), a short how-to, and an honest one-line note on what changes. For `benefit`, quantify when you can ("about 120 kcal less per serving"). Skip water, salt and pepper unless a swap is really useful. Write natural, concise English.
    """

    static let subsSystemBase = """
    You are a precise chef and dietitian helping a home cook adapt one specific recipe. For every ingredient line you are given, explain its role in THIS dish and suggest substitutions available in an ordinary supermarket:
    - `missing`: 1-3 swaps for when the cook does not have it, keeping taste and texture as close as possible.
    - `healthier`: 0-2 swaps that make the dish healthier (less saturated fat, sugar, sodium or refined flour; more fiber or protein) while keeping the same taste and texture. Leave it empty when the ingredient is already a whole food or a swap would clearly hurt the dish.
    """

    static var subsSchema: [String: Any] {
        let opt: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "properties": ["name": ["type": "string"], "amount": ["type": "string"], "how": ["type": "string"],
                           "impact": ["type": "string"], "benefit": ["type": ["string", "null"]]],
            "required": ["name", "amount", "how", "impact", "benefit"],
        ]
        let item: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "properties": ["ingredient": ["type": "string"], "role": ["type": "string"],
                           "missing": ["type": "array", "items": opt], "healthier": ["type": "array", "items": opt]],
            "required": ["ingredient", "role", "missing", "healthier"],
        ]
        return ["type": "object", "additionalProperties": false,
                "properties": ["items": ["type": "array", "items": item],
                               "whole_recipe_tip": ["type": "string"]],
                "required": ["items", "whole_recipe_tip"]]
    }

    static func substitutions(for r: Recipe, key: String) async throws -> RecipeSubstitutions {
        let text = """
        Recipe: \(r.title)\(r.servings.map { " (\($0))" } ?? "")
        Ingredients (return items in this order, `ingredient` copied exactly):
        \(r.ingredients.map { "- \($0)" }.joined(separator: "\n"))
        Method:
        \(r.steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
        `whole_recipe_tip`: one \(AppLang.isHebrew ? "Hebrew" : "English") sentence with the single most effective change to make this dish healthier without losing what makes it good.
        """
        let json = try await call(key: key, system: subsSystem, content: [["type": "text", "text": text]],
                                  schema: subsSchema, effort: "low")
        let d = try JSONSerialization.data(withJSONObject: json)
        var out = try JSONDecoder().decode(RecipeSubstitutions.self, from: d)
        out.createdAt = .now
        return out
    }
}

struct SubOption: Codable, Hashable {
    var name: String
    var amount: String
    var how: String
    var impact: String
    var benefit: String?
}

struct RecipeSubstitutions: Codable, Hashable {
    struct Item: Codable, Hashable {
        var ingredient: String
        var role: String
        var missing: [SubOption]
        var healthier: [SubOption]
    }
    var items: [Item]
    var whole_recipe_tip: String
    var createdAt: Date?
}
