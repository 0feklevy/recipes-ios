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

    /// Adds recipes and folders that are not already in `current` (by id / name).
    static func merge(_ incoming: Library, into current: inout Library) -> Int {
        let known = Set(current.recipes.map(\.id))
        let new = incoming.recipes.filter { !known.contains($0.id) }
        current.recipes.append(contentsOf: new)
        let names = Set(current.folders.map(\.name))
        current.folders.append(contentsOf: incoming.folders.filter { !names.contains($0.name) })
        return new.count
    }

    private static func write(_ media: [String: Data]) {
        for (name, d) in media {
            let safe = name.replacingOccurrences(of: "..", with: "")
            let dest = Container.root.appendingPathComponent(safe)
            try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: dest, options: .atomic)
        }
    }
}
