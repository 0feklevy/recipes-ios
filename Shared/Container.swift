import Foundation
import Security

/// Files shared by the app and the share extension (App Group container).
enum Container {
    static let groupID = "group.com.ofeklevy.recipes"

    static let root: URL = {
        if let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) { return u }
        // Unsigned simulator builds have no group container: fall back to the process's own Application Support.
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recipes", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    static var media: URL { dir("media") }
    static var inbox: URL { dir("inbox") }            // finished recipes waiting for the app to merge
    static var inboxImages: URL { dir("inbox-images") }
    static var library: URL { root.appendingPathComponent("library.json") }
    static var queueURL: URL { root.appendingPathComponent("queue.json") }

    static func dir(_ name: String) -> URL {
        let u = root.appendingPathComponent(name, isDirectory: true)
        if !FileManager.default.fileExists(atPath: u.path) {
            try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        }
        return u
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.withoutEscapingSlashes]; return e
    }()
    static let decoder: JSONDecoder = {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }()

    // MARK: coordinated read/write (app and extension are separate processes)

    static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        var result: T?
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { u in
            if let d = try? Data(contentsOf: u) { result = try? decoder.decode(T.self, from: d) }
        }
        return result
    }

    static func write<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? encoder.encode(value) else { return }
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &err) { u in
            try? data.write(to: u, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    // MARK: queue

    /// True while `item` is leased to `owner` and the lease has not expired.
    static func holdsLease(_ item: PendingImport, owner: String, now: Date = .now) -> Bool {
        item.status == .working && item.leaseOwner == owner && (item.leaseUntil ?? .distantPast) > now
    }

    static func loadQueue() -> [PendingImport] { read([PendingImport].self, from: queueURL) ?? [] }

    /// Read-modify-write the queue under one coordinated write.
    static func updateQueue(_ change: (inout [PendingImport]) -> Void) {
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: queueURL, options: .forMerging, error: &err) { u in
            var q: [PendingImport] = []
            if let d = try? Data(contentsOf: u) {
                // Unreadable queue: never write [] over it.
                guard let decoded = try? decoder.decode([PendingImport].self, from: d) else { return }
                q = decoded
            }
            change(&q)
            if let data = try? encoder.encode(q) { try? data.write(to: u, options: .atomic) }
        }
    }

    static func enqueue(_ item: PendingImport) { updateQueue { $0.append(item) } }

    /// Reset: removes imported media, pending inbox files and the import queue.
    static func clearImportData() {
        let fm = FileManager.default
        for d in [media, inbox, inboxImages] {
            for f in (try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? [] { try? fm.removeItem(at: f) }
        }
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: queueURL, options: .forDeleting, error: &err) { u in
            try? fm.removeItem(at: u)
        }
    }

    // MARK: inbox (recipes finished by the extension)

    static func deliver(_ recipe: Recipe) {
        write(recipe, to: inbox.appendingPathComponent("\(recipe.id).json"))
    }

    static func drainInbox() -> [Recipe] {
        let files = (try? FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)) ?? []
        var out: [Recipe] = []
        for f in files where f.pathExtension == "json" {
            if let r = read(Recipe.self, from: f) {
                out.append(r)
                try? FileManager.default.removeItem(at: f)
            } else {
                let failed = dir("inbox/failed")
                try? FileManager.default.moveItem(at: f, to: failed.appendingPathComponent(f.lastPathComponent))
            }
        }
        return out
    }

    // MARK: images

    /// Looks for media in the container first (imports), then in the bundled seed.
    static func imageURL(_ name: String?) -> URL? {
        guard let name, !name.isEmpty else { return nil }
        if let c = mediaURL(name), FileManager.default.fileExists(atPath: c.path) { return c }
        return AppBundle.resource("Seed/\(name)")
    }

    /// A media name is only valid as `media/<safe file name>`.
    static func isSafeMediaName(_ name: String) -> Bool {
        name.range(of: "^media/[A-Za-z0-9@._-]+$", options: .regularExpression) != nil && !name.contains("..")
    }

    /// Resolves a `media/<file>` name inside the container's media folder; nil if the name is unsafe or escapes it.
    static func mediaURL(_ name: String) -> URL? {
        guard isSafeMediaName(name) else { return nil }
        let base = root.appendingPathComponent("media", isDirectory: true).standardizedFileURL
        let url = root.appendingPathComponent(name).standardizedFileURL
        guard url.path.hasPrefix(base.path + "/") else { return nil }
        return url
    }

    static func saveMedia(_ data: Data, name: String) -> String {
        var safe = String(name.unicodeScalars.map { c in
            c.isASCII && (CharacterSet.alphanumerics.contains(c) || "@._-".unicodeScalars.contains(c)) ? Character(c) : "_"
        })
        if safe != name {   // keep names unique after replacing unsafe characters (stable FNV-1a hash)
            var h: UInt64 = 14695981039346656037
            for b in name.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
            safe = "\(h)-" + safe
        }
        let rel = "media/\(safe)"
        if let url = mediaURL(rel) { try? data.write(to: url, options: .atomic) }
        return rel
    }
}

/// The Claude API key lives in the Keychain, shared with the extension through a keychain access group.
enum Secrets {
    private static let service = "com.ofeklevy.recipes.claude"
    private static var accessGroup: String? {
        guard let prefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String,
              !prefix.isEmpty, !prefix.contains("$(") else { return nil }
        return prefix + "com.ofeklevy.recipes.shared"
    }

    private static func query() -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: "api-key"]
        if let g = accessGroup { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    static var claudeKey: String? {
        get {
            var q = query()
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: AnyObject?
            if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data {
                return String(data: d, encoding: .utf8)
            }
            // Fallback for builds without keychain sharing (unsigned simulator)
            return UserDefaults(suiteName: Container.groupID)?.string(forKey: "claudeKeyFallback")
        }
        set {
            SecItemDelete(query() as CFDictionary)
            UserDefaults(suiteName: Container.groupID)?.removeObject(forKey: "claudeKeyFallback")
            guard let v = newValue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return }
            var q = query()
            q[kSecValueData as String] = Data(v.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            if SecItemAdd(q as CFDictionary, nil) != errSecSuccess {
                UserDefaults(suiteName: Container.groupID)?.set(v, forKey: "claudeKeyFallback")
            }
        }
    }
}

/// Settings shared with the extension.
enum SharedSettings {
    static var defaults: UserDefaults { UserDefaults(suiteName: Container.groupID) ?? .standard }
    static var model: String {
        get { defaults.string(forKey: "model") ?? "claude-opus-5-5" }
        set { defaults.set(newValue, forKey: "model") }
    }
    /// Explicit consent to send shared posts / photos to Anthropic (App Review guideline 5.1.2).
    static var aiConsent: Bool {
        get { defaults.bool(forKey: "aiConsent") }
        set { defaults.set(newValue, forKey: "aiConsent") }
    }
    static var webSearch: Bool {
        get { defaults.object(forKey: "webSearch") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "webSearch") }
    }
}
