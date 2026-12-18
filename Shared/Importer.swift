import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - HTML helpers

enum HTML {
    static func decode(_ s: String) -> String {
        var out = s
        let named = ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " ", "&#064;": "@"]
        for (k, v) in named where k != "&amp;" { out = out.replacingOccurrences(of: k, with: v) }
        let re = try! NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);")
        for m in re.matches(in: out, range: NSRange(out.startIndex..., in: out)).reversed() {
            guard let r = Range(m.range, in: out), let nr = Range(m.range(at: 2), in: out) else { continue }
            let hex = (Range(m.range(at: 1), in: out).map { !out[$0].isEmpty }) ?? false
            if let code = UInt32(out[nr], radix: hex ? 16 : 10), let sc = Unicode.Scalar(code) {
                out.replaceSubrange(r, with: String(Character(sc)))
            }
        }
        return out.replacingOccurrences(of: "&amp;", with: "&")
    }

    static func text(_ html: String) -> String {
        var s = html.replacingOccurrences(of: "(?is)<(script|style|noscript|svg)[^>]*>.*?</\\1>", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)<br\\s*/?>|</p>|</li>|</h[1-6]>|</div>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        s = decode(s)
        s = s.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\n\\s*\\n+", with: "\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func meta(_ html: String, _ prop: String) -> String? {
        let p1 = "<meta[^>]+(?:property|name)=\"\(prop)\"[^>]+content=\"([^\"]*)\""
        let p2 = "<meta[^>]+content=\"([^\"]*)\"[^>]+(?:property|name)=\"\(prop)\""
        for p in [p1, p2] {
            if let r = html.range(of: p, options: [.regularExpression, .caseInsensitive]) {
                let m = String(html[r])
                if let c = m.range(of: "content=\"([^\"]*)\"", options: .regularExpression) {
                    return decode(String(m[c]).replacingOccurrences(of: "content=\"", with: "").dropLast().description)
                }
            }
        }
        return nil
    }

    /// The schema.org Recipe object from <script type="application/ld+json">, as compact JSON text.
    static func jsonLDRecipe(_ html: String) -> String? {
        let re = try! NSRegularExpression(pattern: "(?is)<script[^>]+application/ld\\+json[^>]*>(.*?)</script>")
        for m in re.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let r = Range(m.range(at: 1), in: html) else { continue }
            let body = String(html[r])
            guard let data = body.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: data) else { continue }
            if let found = findRecipe(obj), let d = try? JSONSerialization.data(withJSONObject: found), let s = String(data: d, encoding: .utf8) {
                return String(s.prefix(30000))
            }
        }
        return nil
    }

    private static func findRecipe(_ o: Any) -> Any? {
        if let d = o as? [String: Any] {
            let t = d["@type"]
            if (t as? String) == "Recipe" || (t as? [String])?.contains("Recipe") == true { return d }
            if let g = d["@graph"] { return findRecipe(g) }
            for v in d.values { if let r = findRecipe(v) { return r } }
        } else if let a = o as? [Any] {
            for v in a { if let r = findRecipe(v) { return r } }
        }
        return nil
    }

    /// First link in `text`. By default social-media links are skipped (a caption's link is the recipe site);
    /// pass `includeSocial: true` for pasted / shared text, where an Instagram or TikTok link is the post itself.
    static func firstURL(in text: String, includeSocial: Bool = false) -> URL? {
        let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let ms = det?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        return ms.compactMap { $0.url }.first { u in
            let h = u.host ?? ""
            if includeSocial { return !h.contains("linktr.ee") }
            return !h.contains("instagram.com") && !h.contains("tiktok.com") && !h.contains("linktr.ee")
        }
    }
}

// MARK: - Source material gathered before calling Claude

struct SourceMaterial {
    var url: URL?
    var platform: String = "web"
    var author: String?
    var caption: String?
    var pageTitle: String?
    var pageText: String?
    var jsonLD: String?
    var externalURL: URL?
    var imageData: Data?          // main photo / thumbnail
    var avatarData: Data?
    var extraImages: [Data] = []  // screenshots / scans
}

enum ImportError: LocalizedError {
    case noKey, noConsent, notRecipe(String), network(String), api(String), parse, truncated
    var errorDescription: String? {
        switch self {
        case .noConsent: return String(localized: "כדי לחלץ מתכונים צריך לאשר שליחת התוכן ל-Claude (בהגדרות).")
        case .noKey: return String(localized: "חסר מפתח Claude API. אפשר להוסיף אותו בהגדרות.")
        case .notRecipe(let why): return String(localized: "לא נמצא מתכון בפוסט הזה. \(why)")
        case .network(let m): return String(localized: "בעיית רשת: \(m)")
        case .api(let m): return String(localized: "שגיאה מ-Claude: \(m)")
        case .parse: return String(localized: "לא הצלחתי לקרוא את התשובה. נסה שוב.")
        case .truncated: return String(localized: "התשובה נחתכה כי המתכון ארוך מדי. נסה שוב או שתף חלק קצר יותר.")
        }
    }
}

enum Fetch {
    static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    static func get(_ url: URL, timeout: TimeInterval = 20) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("he-IL,he;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        let (d, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, !(200..<400).contains(h.statusCode) {
            throw ImportError.network("HTTP \(h.statusCode)")
        }
        return d
    }
    static func string(_ url: URL) async throws -> String {
        let d = try await get(url)
        return String(data: d, encoding: .utf8) ?? String(decoding: d, as: UTF8.self)
    }
}

// MARK: - Importer

struct Importer {
    typealias Progress = @Sendable (String, Double) -> Void

    /// Gathers the post, then asks Claude to turn it into a Hebrew recipe.
    static func run(_ item: PendingImport, progress: @escaping Progress) async throws -> Recipe {
        guard SharedSettings.aiConsent else { throw ImportError.noConsent }
        guard let key = Secrets.claudeKey, !key.isEmpty else { throw ImportError.noKey }
        var src = SourceMaterial()
        switch item.kind {
        case .url:
            guard let s = item.url, let url = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)) else { throw ImportError.parse }
            progress(String(localized: "קורא את הפוסט…"), 0.12)
            src = try await gather(url)
        case .text:
            src.caption = item.text
            if let t = item.text, let u = HTML.firstURL(in: t, includeSocial: true) ?? URL(string: t.trimmingCharacters(in: .whitespacesAndNewlines)), u.scheme?.hasPrefix("http") == true, t.count < 400 {
                progress(String(localized: "קורא את הקישור…"), 0.12)
                src = (try? await gather(u)) ?? src
                if src.caption == nil { src.caption = t }
            }
        case .images:
            src.platform = "photo"
            for f in item.imageFiles {
                if let d = try? Data(contentsOf: Container.inboxImages.appendingPathComponent(f)) { src.extraImages.append(d) }
            }
            src.caption = item.text
        }

        if let ext = src.externalURL, src.jsonLD == nil {
            progress(String(localized: "פותח את אתר המתכון…"), 0.3)
            if let html = try? await Fetch.string(ext) {
                src.jsonLD = HTML.jsonLDRecipe(html)
                if src.jsonLD == nil { src.pageText = String(HTML.text(html).prefix(24000)) }
            }
        }

        progress(String(localized: "מחלץ מרכיבים ושלבים…"), 0.45)
        let draft = try await Claude.extract(src, key: key, progress: progress)
        progress(String(localized: "מסדר את המתכון…"), 0.92)

        var r = draft.recipe(source: src)
        if let img = src.imageData ?? src.extraImages.first {
            r.image = Container.saveMedia(downscale(img, max: 1080), name: "\(r.id).jpg")
        }
        if let av = src.avatarData, let a = src.author {
            r.avatar = Container.saveMedia(downscale(av, max: 160), name: "@\(a).jpg")
        }
        return r
    }

    static func gather(_ url: URL) async throws -> SourceMaterial {
        var s = SourceMaterial(url: url)
        let host = url.host?.lowercased() ?? ""
        if host.contains("instagram.com") {
            s.platform = "instagram"
            let parts = url.pathComponents
            if let i = parts.firstIndex(where: { ["p", "reel", "reels", "tv"].contains($0) }), i + 1 < parts.count {
                let code = parts[i + 1]
                let embed = URL(string: "https://www.instagram.com/p/\(code)/embed/captioned/")!
                let html = try await Fetch.string(embed)
                if let r = html.range(of: "(?s)class=\"Caption\">.*?(?=<div class=\"CaptionComments|<div class=\"SocialProof|</div>\\s*</div>\\s*<div class=\"Footer)", options: .regularExpression) {
                    var cap = String(html[r]).replacingOccurrences(of: "class=\"Caption\">", with: "")
                    cap = cap.replacingOccurrences(of: "(?s)<a class=\"CaptionUsername\".*?</a>", with: "", options: .regularExpression)
                    s.caption = HTML.text(cap)
                }
                if let r = html.range(of: "class=\"UsernameText\">([^<]+)<", options: .regularExpression) {
                    s.author = HTML.decode(String(html[r]).replacingOccurrences(of: "class=\"UsernameText\">", with: "").dropLast().description)
                } else if let r = html.range(of: "Instagram post shared by &#064;([A-Za-z0-9._]+)", options: .regularExpression) {
                    s.author = String(html[r]).components(separatedBy: "&#064;").last
                }
                if let r = html.range(of: "class=\"EmbeddedMediaImage\"[^>]*src=\"([^\"]+)\"", options: .regularExpression) {
                    let m = String(html[r])
                    if let sr = m.range(of: "src=\"[^\"]+\"", options: .regularExpression) {
                        let u = HTML.decode(String(m[sr]).dropFirst(5).dropLast().description)
                        if let iu = URL(string: u) { s.imageData = try? await Fetch.get(iu) }
                    }
                }
                if let r = html.range(of: "<img src=\"([^\"]+s150x150[^\"]+)\"", options: .regularExpression) {
                    let u = HTML.decode(String(html[r]).replacingOccurrences(of: "<img src=\"", with: "").dropLast().description)
                    if let iu = URL(string: u) { s.avatarData = try? await Fetch.get(iu) }
                }
            }
        } else if host.contains("tiktok.com") {
            s.platform = "tiktok"
            var comps = URLComponents(string: "https://www.tiktok.com/oembed")!
            comps.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
            if let d = try? await Fetch.get(comps.url!), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                s.caption = o["title"] as? String
                s.author = o["author_unique_id"] as? String ?? o["author_name"] as? String
                if let t = o["thumbnail_url"] as? String, let tu = URL(string: t) { s.imageData = try? await Fetch.get(tu) }
            }
        } else {
            s.platform = host.contains("youtu") ? "youtube" : "web"
            let html = try await Fetch.string(url)
            s.pageTitle = HTML.meta(html, "og:title")
            s.caption = HTML.meta(html, "og:description") ?? HTML.meta(html, "description")
            s.jsonLD = HTML.jsonLDRecipe(html)
            if s.jsonLD == nil { s.pageText = String(HTML.text(html).prefix(24000)) }
            if let og = HTML.meta(html, "og:image"), let iu = URL(string: og, relativeTo: url) { s.imageData = try? await Fetch.get(iu.absoluteURL) }
            s.author = HTML.meta(html, "og:site_name") ?? host.replacingOccurrences(of: "www.", with: "")
        }
        if let cap = s.caption { s.externalURL = HTML.firstURL(in: cap) }
        return s
    }

    /// Downscales with ImageIO (never decodes the full bitmap) and re-encodes as JPEG 0.8. Returns the input if it cannot be decoded.
    static func downscale(_ data: Data, max: CGFloat) -> Data {
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithData(data as CFData, opts as CFDictionary) else { return data }
        return thumbnailJPEG(src, max: max) ?? data
    }

    /// Same as `downscale(_:max:)` but reads straight from a file, so a 48 MP original is never held in memory.
    static func downscale(fileAt url: URL, max: CGFloat) -> Data? {
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, opts as CFDictionary) else { return nil }
        return thumbnailJPEG(src, max: max)
    }

    private static func thumbnailJPEG(_ src: CGImageSource, max: CGFloat) -> Data? {
        // Never upscale: the thumbnail API would stretch a small image to the max size.
        var longest = max
        if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? CGFloat, let h = props[kCGImagePropertyPixelHeight] as? CGFloat {
            longest = Swift.min(max, Swift.max(w, h))
        }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: longest,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}
