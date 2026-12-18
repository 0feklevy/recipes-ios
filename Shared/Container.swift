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

    static func loadQueue() -> [PendingImport] { read([PendingImport].self, from: queueURL) ?? [] }

    /// Read-modify-write the queue under one coordinated write.
    static func updateQueue(_ change: (inout [PendingImport]) -> Void) {
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: queueURL, options: .forMerging, error: &err) { u in
            var q: [PendingImport] = []
            if let d = try? Data(contentsOf: u) { q = (try? decoder.decode([PendingImport].self, from: d)) ?? [] }
            change(&q)
            if let data = try? encoder.encode(q) { try? data.write(to: u, options: .atomic) }
        }
    }

    static func enqueue(_ item: PendingImport) { updateQueue { $0.append(item) } }

    // MARK: inbox (recipes finished by the extension)

    static func deliver(_ recipe: Recipe) {
        write(recipe, to: inbox.appendingPathComponent("\(recipe.id).json"))
    }

    static func drainInbox() -> [Recipe] {
        let files = (try? FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil)) ?? []
        var out: [Recipe] = []
        for f in files where f.pathExtension == "json" {
            if let r = read(Recipe.self, from: f) { out.append(r) }
            try? FileManager.default.removeItem(at: f)
        }
        return out
    }

    // MARK: images

    /// Looks for media in the container first (imports), then in the bundled seed.
    static func imageURL(_ name: String?) -> URL? {
        guard let name, !name.isEmpty else { return nil }
        let c = root.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: c.path) { return c }
        return AppBundle.resource("Seed/\(name)")
    }

    static func saveMedia(_ data: Data, name: String) -> String {
        let rel = "media/\(name)"
        try? data.write(to: root.appendingPathComponent(rel), options: .atomic)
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
