import Foundation

// MARK: - Bundle access that works from the app and from the share extension

enum AppBundle {
    /// The main app bundle, also when running inside the .appex (which lives in App.app/PlugIns/).
    static let url: URL = {
        let b = Bundle.main.bundleURL
        return b.pathExtension == "appex" ? b.deletingLastPathComponent().deletingLastPathComponent() : b
    }()
    static func resource(_ path: String) -> URL? {
        let u = url.appendingPathComponent(path)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
}

// MARK: - Ingredient catalog (175 canonical ingredients with generated images)

struct CatalogItem: Codable, Hashable, Identifiable {
    var id: String
    var he: String
    var en: String            // image-prompt description (historical)
    var name_en: String?
    var aisle: String
    var kw: [String]

    var imageURL: URL? { AppBundle.resource("IngredientImages/\(id).jpg") }
    var name: String { AppLang.isHebrew ? he : (name_en ?? id.replacingOccurrences(of: "-", with: " ")) }
}

/// The app's UI language: Hebrew when the device prefers Hebrew, else English.
enum AppLang {
    static var isHebrew: Bool { (Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "he").hasPrefix("he") }
}

enum Aisle {
    static let order = ["produce", "herbs", "meat", "fish", "dairy", "bakery", "grains", "canned", "sauces", "spices", "baking", "pantry", "other"]
    static func name(_ key: String) -> String {
        switch key {
        case "produce": return String(localized: "ירקות ופירות")
        case "herbs": return String(localized: "עשבי תיבול")
        case "meat": return String(localized: "בשר ועוף")
        case "fish": return String(localized: "דגים ופירות ים")
        case "dairy": return String(localized: "חלב וביצים")
        case "bakery": return String(localized: "מאפייה")
        case "grains": return String(localized: "אורז, פסטה ואטריות")
        case "canned": return String(localized: "שימורים וצירים")
        case "sauces": return String(localized: "רטבים ושמנים")
        case "spices": return String(localized: "תבלינים")
        case "baking": return String(localized: "אפייה")
        case "pantry": return String(localized: "מזווה")
        default: return String(localized: "שונות")
        }
    }
}

final class Catalog {
    static let shared = Catalog()
    let items: [CatalogItem]
    let byID: [String: CatalogItem]
    private let pairs: [(String, CatalogItem)]
    private var cache: [String: CatalogItem?] = [:]
    private let lock = NSLock()

    init() {
        var list: [CatalogItem] = []
        if let u = AppBundle.resource("Seed/ingredients.json"), let d = try? Data(contentsOf: u) {
            list = (try? JSONDecoder().decode([CatalogItem].self, from: d)) ?? []
        }
        items = list
        byID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        pairs = list.flatMap { item in item.kw.map { ($0, item) } }.sorted { $0.0.count > $1.0.count }
    }

    /// Same rules as tools/match.py: strip "(...)", take the part after a group label "לרוטב: ...",
    /// keep the first alternative, then the longest keyword wins.
    func match(_ line: String) -> CatalogItem? {
        lock.lock(); defer { lock.unlock() }
        if let c = cache[line] { return c }
        var x = line.lowercased().replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
        if let r = x.range(of: ":"), x.distance(from: x.startIndex, to: r.lowerBound) < 28 {
            x = String(x[r.upperBound...])
        }
        if let r = x.range(of: "[,;]| או | or ", options: .regularExpression) { x = String(x[..<r.lowerBound]) }
        let padded = " " + x + " "
        var found: CatalogItem?
        for (k, item) in pairs {
            if k.count > 3 {
                if padded.contains(k) { found = item; break }
            } else {
                let pattern = "(^|[\\s\\d״\"'׳/\\-–])" + NSRegularExpression.escapedPattern(for: k) + "(?=$|[\\s,.:;)])"
                if padded.range(of: pattern, options: .regularExpression) != nil { found = item; break }
            }
        }
        cache[line] = found
        return found
    }

    /// Compact list for the extraction prompt: "id=שם".
    var promptList: String { items.map { "\($0.id)=\($0.he)" }.joined(separator: ", ") }
    var promptListEn: String { items.map { "\($0.id)=\($0.name)" }.joined(separator: ", ") }
}

// MARK: - Parsing a free-text ingredient line

struct IngredientLine: Hashable {
    var raw: String
    var group: String?        // "לרוטב"
    var amount: Double?       // 2, 0.5
    var amountHigh: Double?   // ranges "2–3"
    var unit: String?         // "כוסות"
    var name: String          // the rest
    var approx: Bool = false

    static let units: [String] = [
        "כוסות", "כוס", "כפות", "כף", "כפיות", "כפית", "גרם", "ג׳", "ג'", "ק\"ג", "ק״ג", "קילו", "קילוגרם",
        "מ\"ל", "מ״ל", "מיליליטר", "ליטר", "ליטרים", "יחידות", "יחידה", "שיני", "שן", "פרוסות", "פרוסה",
        "חבילות", "חבילה", "קופסאות", "קופסה", "קופסת", "פחיות", "פחית", "אונקיות", "אונקיה", "פאונד", "קורט",
        "חופן", "צרור", "ענפי", "ענף", "גבעולי", "גבעול", "ראשי", "ראש", "ס\"מ", "ס״מ",
        "oz", "lb", "lbs", "g", "kg", "ml", "l", "cup", "cups", "tbsp", "tsp"
    ]
    private static let wordNumbers: [String: Double] = ["חצי": 0.5, "רבע": 0.25, "שליש": 1.0/3, "אחד": 1, "אחת": 1, "שתי": 2, "שני": 2, "שלוש": 3, "ארבע": 4]
    private static let vulgar: [Character: Double] = ["½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0/3, "⅔": 2.0/3, "⅛": 0.125]

    init(_ raw: String) {
        self.raw = raw
        var s = raw.trimmingCharacters(in: .whitespaces)
        if let r = s.range(of: ":"), s.distance(from: s.startIndex, to: r.lowerBound) < 28,
           !s[..<r.lowerBound].contains(where: { $0.isNumber }) {
            group = String(s[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            s = String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        if s.hasPrefix("כ־") || s.hasPrefix("כ-") || s.hasPrefix("כ ") { approx = true; s = String(s.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
        let (a, hi, rest) = Self.leadingNumber(s)
        amount = a; amountHigh = hi; s = rest
        if amount != nil {
            for u in Self.units {
                if s.hasPrefix(u + " ") || s == u {
                    unit = u; s = String(s.dropFirst(u.count)).trimmingCharacters(in: .whitespaces); break
                }
            }
        }
        name = s.isEmpty ? raw : s
    }

    /// "2", "1/2", "1 1/2", "1.5", "½", "2–3", "1-2", "חצי"
    static func leadingNumber(_ s: String) -> (Double?, Double?, String) {
        let chars = Array(s)
        var i = 0
        func number() -> Double? {
            var val: Double? = nil
            var digits = ""
            while i < chars.count, chars[i].isASCII, chars[i].isNumber || chars[i] == "." || chars[i] == "/" { digits.append(chars[i]); i += 1 }
            if !digits.isEmpty {
                if digits.contains("/") {
                    let p = digits.split(separator: "/"); if p.count == 2, let a = Double(p[0]), let b = Double(p[1]), b != 0 { val = a / b }
                } else { val = Double(digits) }
                // mixed number "1 1/2" or "1½"
                if i < chars.count, let v = vulgar[chars[i]] { val = (val ?? 0) + v; i += 1 }
                else if i + 3 < chars.count, chars[i] == " ", chars[i+1].isNumber, chars[i+2] == "/" , chars[i+3].isNumber {
                    if let a = Double(String(chars[i+1])), let b = Double(String(chars[i+3])), b != 0 { val = (val ?? 0) + a / b; i += 4 }
                }
            } else if i < chars.count, let v = vulgar[chars[i]] { val = v; i += 1 }
            return val
        }
        var lo = number()
        if lo == nil {
            for (w, v) in wordNumbers where s.hasPrefix(w + " ") { lo = v; i = w.count; break }
        }
        guard let low = lo else { return (nil, nil, s) }
        var hi: Double? = nil
        let save = i
        while i < chars.count, chars[i] == " " { i += 1 }
        if i < chars.count, "–-—".contains(chars[i]) {
            i += 1
            while i < chars.count, chars[i] == " " { i += 1 }
            if let h = number() { hi = h } else { i = save }
        } else { i = save }
        let rest = String(chars[i...]).trimmingCharacters(in: .whitespaces)
        return (low, hi, rest)
    }
}

// MARK: - Scaling and unit conversion

enum UnitSystem: String, CaseIterable, Codable { case original, metric, us
    var label: String { switch self { case .original: String(localized: "מקורי"); case .metric: String(localized: "מטרי"); case .us: String(localized: "אמריקאי") } }
}

enum Quantity {
    static func format(_ v: Double, fractions: Bool) -> String {
        guard v.isFinite, v > 0 else { return "" }
        if fractions {
            let whole = floor(v), frac = v - whole
            let table: [(Double, String)] = [(0, ""), (0.125, "⅛"), (0.25, "¼"), (1.0/3, "⅓"), (0.5, "½"), (2.0/3, "⅔"), (0.75, "¾"), (1, "")]
            let best = table.min { abs($0.0 - frac) < abs($1.0 - frac) }!
            let w = Int(whole) + (best.0 == 1 ? 1 : 0)
            if w == 0 && best.1.isEmpty { return "⅛" }   // never round a small amount up to 1 (or down to 0)
            if best.1.isEmpty { return "\(w)" }
            return w == 0 ? best.1 : "\(w)\(best.1)"
        }
        if v >= 100 { return String(Int((v / 5).rounded() * 5)) }
        if v >= 10 { return String(Int(v.rounded())) }
        let r = max((v * 10).rounded() / 10, 0.1)
        return r == floor(r) ? String(Int(r)) : String(r)
    }

    private static let spoonish: Set<String> = ["כוסות", "כוס", "כפות", "כף", "כפיות", "כפית", "cup", "cups", "tbsp", "tsp"]

    /// Returns (bold quantity part, rest of the line) after scaling and conversion.
    static func render(_ line: IngredientLine, factor: Double, system: UnitSystem, hebrew: Bool = AppLang.isHebrew) -> (qty: String?, text: String) {
        guard var a = line.amount else { return (nil, line.name) }
        var hi = line.amountHigh
        a *= factor; hi = hi.map { $0 * factor }
        var unit = line.unit
        // conversion
        if let u = unit {
            switch (system, u) {
            case (.metric, "כוס"), (.metric, "כוסות"), (.metric, "cup"), (.metric, "cups"):
                a *= 240; hi = hi.map { $0 * 240 }; unit = "מ״ל"
            case (.metric, "אונקיות"), (.metric, "אונקיה"), (.metric, "oz"):
                a *= 28.35; hi = hi.map { $0 * 28.35 }; unit = "גרם"
            case (.metric, "פאונד"), (.metric, "lb"), (.metric, "lbs"):
                a *= 453.6; hi = hi.map { $0 * 453.6 }; unit = "גרם"
            case (.us, "גרם"), (.us, "g"):
                if a >= 200 { a /= 453.6; hi = hi.map { $0 / 453.6 }; unit = "פאונד" } else { a /= 28.35; hi = hi.map { $0 / 28.35 }; unit = "אונקיות" }
            case (.us, "ק\"ג"), (.us, "ק״ג"), (.us, "קילו"), (.us, "kg"):
                a *= 2.2046; hi = hi.map { $0 * 2.2046 }; unit = "פאונד"
            case (.us, "מ\"ל"), (.us, "מ״ל"), (.us, "ml"):
                if a >= 60 { a /= 240; hi = hi.map { $0 / 240 }; unit = "כוסות" } else { a /= 15; hi = hi.map { $0 / 15 }; unit = "כפות" }
            case (.us, "ליטר"), (.us, "l"):
                a *= 4.17; hi = hi.map { $0 * 4.17 }; unit = "כוסות"
            default: break
            }
        }
        let frac = unit.map { spoonish.contains($0) || $0 == "פאונד" } ?? true
        var q = format(a, fractions: frac)
        if let h = hi { q += "–" + format(h, fractions: frac) }
        if line.approx { q = (hebrew ? "כ־" : "~") + q }
        if let u = unit { q += " " + (hebrew ? u : (englishUnits[u] ?? u)) }
        return (q, line.name)
    }

    /// Hebrew unit words shown in English UI.
    static let englishUnits: [String: String] = [
        "כוסות": "cups", "כוס": "cup", "כפות": "tbsp", "כף": "tbsp", "כפיות": "tsp", "כפית": "tsp", "גרם": "g", "ג׳": "g", "ג'": "g",
        "ק\"ג": "kg", "ק״ג": "kg", "קילו": "kg", "קילוגרם": "kg", "מ\"ל": "ml", "מ״ל": "ml", "מיליליטר": "ml", "ליטר": "l", "ליטרים": "l",
        "יחידות": "pcs", "יחידה": "pc", "שיני": "cloves", "שן": "clove", "פרוסות": "slices", "פרוסה": "slice", "חבילות": "packs", "חבילה": "pack",
        "קופסאות": "cans", "קופסה": "can", "קופסת": "can", "פחיות": "cans", "פחית": "can", "אונקיות": "oz", "אונקיה": "oz", "פאונד": "lb",
        "קורט": "pinch", "חופן": "handful", "צרור": "bunch", "ענפי": "sprigs", "ענף": "sprig", "גבעולי": "stalks", "גבעול": "stalk",
        "ראשי": "heads", "ראש": "head", "ס\"מ": "cm", "ס״מ": "cm",
    ]

    /// Converts temperatures inside step text when the user picks metric ("350°F" → "175°C").
    static func convertTemperatures(_ text: String, system: UnitSystem) -> String {
        guard system == .metric else { return text }
        let re = try! NSRegularExpression(pattern: "(\\d{3})\\s?°?\\s?(F|פרנהייט)")
        var out = text
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let r = Range(m.range, in: out), let nr = Range(m.range(at: 1), in: out), let f = Double(out[nr]) else { continue }
            let c = Int(((f - 32) * 5 / 9 / 5).rounded() * 5)
            out.replaceSubrange(r, with: "\(c)°C")
        }
        return out
    }
}
