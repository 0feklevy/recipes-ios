import Foundation

/// Backup file: the whole library plus every media file it references, so it restores on another phone.
/// Also reads a "seed pack" ({format:"seed", recipes:[SeedRecipe], media:{path: base64}}), used for the owner's
/// personal starter library (it is never bundled in the public app).
struct BackupFile: Codable {
    var format = "savr"
    var version = 1
    var library: Library
    var media: [String: Data]
}

private struct SeedPack: Decodable {
    var format: String
    var recipes: [SeedRecipe]
    var media: [String: Data]?
}

enum Backup {
    enum Result { case replaced(Int), merged(Int) }

    static func export(_ lib: Library) throws -> URL {
        var media: [String: Data] = [:]
        for r in lib.recipes {
            for name in [r.image, r.avatar].compactMap({ $0 }) where media[name] == nil {
                if let u = Container.imageURL(name), let d = try? Data(contentsOf: u) { media[name] = d }
            }
        }
        let file = BackupFile(library: lib, media: media)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("Savr-\(Store.dayKey(.now)).json")
        try Container.encoder.encode(file).write(to: u, options: .atomic)
        return u
    }

    /// Reads a backup or seed pack. Media files are written to the container; returns the library to use.
    static func read(_ data: Data) throws -> Library {
        if let b = try? Container.decoder.decode(BackupFile.self, from: data), b.format == "savr" {
            write(b.media)
            return b.library
        }
        let pack = try JSONDecoder().decode(SeedPack.self, from: data)
        guard pack.format == "seed" else { throw CocoaError(.fileReadCorruptFile) }
        write(pack.media ?? [:])
        var lib = Library()
        lib.recipes = pack.recipes.enumerated().map { $0.element.recipe(order: $0.offset) }
        lib.folders = Store.autoFolders(lib.recipes)
        return lib
    }

    /// Restores `incoming` into `current`. An empty library is replaced wholesale; otherwise everything is merged.
    /// Returns the number of recipes added.
    @discardableResult
    static func restore(_ incoming: Library, into current: inout Library) -> Int {
        if current.recipes.isEmpty {
            var l = incoming
            l.seenOnboarding = true
            current = l
            return incoming.recipes.count
        }
        let known = Set(current.recipes.map(\.id))
        let new = incoming.recipes.filter { !known.contains($0.id) }
        current.recipes.append(contentsOf: new)
        for f in incoming.folders {
            if let i = current.folders.firstIndex(where: { $0.name == f.name }) {
                let have = Set(current.folders[i].recipeIDs)
                current.folders[i].recipeIDs.append(contentsOf: f.recipeIDs.filter { !have.contains($0) })
            } else {
                current.folders.append(f)
            }
        }
        let groceryIDs = Set(current.grocery.map(\.id))
        current.grocery.append(contentsOf: incoming.grocery.filter { !groceryIDs.contains($0.id) })
        let groceryRecipes = Set(current.groceryRecipeIDs)
        current.groceryRecipeIDs.append(contentsOf: incoming.groceryRecipeIDs.filter { !groceryRecipes.contains($0) })
        let planIDs = Set(current.plan.map(\.id))
        current.plan.append(contentsOf: incoming.plan.filter { !planIDs.contains($0.id) })
        let pantry = Set(current.pantry)
        current.pantry.append(contentsOf: incoming.pantry.filter { !pantry.contains($0) })
        return new.count
    }

    /// Result of the last media write, shown after an import: (saved, total, first error).
    nonisolated(unsafe) static var lastMedia: (saved: Int, total: Int, error: String?) = (0, 0, nil)

    private static func write(_ media: [String: Data]) {
        var saved = 0; var err: String?
        for (name, d) in media {
            guard let dest = Container.mediaURL(name) else { err = err ?? "bad name \(name)"; continue }
            do {
                try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                try d.write(to: dest, options: .atomic)
                saved += 1
            } catch { err = err ?? error.localizedDescription }
        }
        lastMedia = (saved, media.count, err)
    }
}
