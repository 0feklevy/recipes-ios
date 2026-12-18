import XCTest
@testable import Recipes

final class IngredientParsingTests: XCTestCase {
    func testAmountUnitName() {
        let l = IngredientLine("2 כוסות קמח")
        XCTAssertEqual(l.amount, 2)
        XCTAssertEqual(l.unit, "כוסות")
        XCTAssertEqual(l.name, "קמח")
    }

    func testGroupPrefix() {
        let l = IngredientLine("לרוטב: 3 כפות רוטב סויה")
        XCTAssertEqual(l.group, "לרוטב")
        XCTAssertEqual(l.amount, 3)
        XCTAssertEqual(l.unit, "כפות")
    }

    func testFractionsAndRanges() {
        XCTAssertEqual(IngredientLine("½ כפית מלח").amount, 0.5)
        let r = IngredientLine("2-3 שיני שום")
        XCTAssertEqual(r.amount, 2)
        XCTAssertEqual(r.amountHigh, 3)
    }

    func testWordNumberAndApprox() {
        XCTAssertEqual(IngredientLine("חצי כוס שמן").amount, 0.5)
        XCTAssertTrue(IngredientLine("כ־200 גרם עוף").approx)
    }

    func testNoAmount() {
        let l = IngredientLine("מלח ופלפל לפי הטעם")
        XCTAssertNil(l.amount)
    }
}

final class QuantityTests: XCTestCase {
    func testScaling() {
        let r = Quantity.render(IngredientLine("2 כוסות קמח"), factor: 2, system: .original, hebrew: true)
        XCTAssertEqual(r.qty, "4 כוסות")
    }

    func testHalfUsesVulgarFraction() {
        let r = Quantity.render(IngredientLine("1 כף שמן"), factor: 0.5, system: .original, hebrew: true)
        XCTAssertEqual(r.qty, "½ כף")
    }

    func testMetricCups() {
        let r = Quantity.render(IngredientLine("1 cup flour"), factor: 1, system: .metric, hebrew: true)
        XCTAssertEqual(r.qty, "240 מ״ל")
        XCTAssertEqual(Quantity.render(IngredientLine("1 cup flour"), factor: 1, system: .metric, hebrew: false).qty, "240 ml")
    }

    func testSmallFractionNeverRoundsUpToOne() {
        let r = Quantity.render(IngredientLine("¼ tsp salt"), factor: 0.25, system: .original, hebrew: false)
        XCTAssertNotEqual(r.qty?.split(separator: " ").first, "1")
        XCTAssertTrue(r.qty?.hasPrefix("⅛") == true || r.qty?.hasPrefix("0.") == true, r.qty ?? "nil")
    }

    func testZeroServingsIsNil() {
        var r = Recipe(title: "x"); r.servings = "0"
        XCTAssertNil(r.baseServings)
    }

    func testTemperature() {
        XCTAssertEqual(Quantity.convertTemperatures("Bake at 350°F", system: .metric), "Bake at 175°C")
        XCTAssertEqual(Quantity.convertTemperatures("Bake at 350°F", system: .original), "Bake at 350°F")
    }
}

final class CatalogTests: XCTestCase {
    func testCatalogLoads() {
        XCTAssertGreaterThan(Catalog.shared.items.count, 150)
    }

    func testMatches() {
        XCTAssertEqual(Catalog.shared.match("3 שיני שום כתושות")?.id, "garlic")
        XCTAssertEqual(Catalog.shared.match("2 כפות רוטב סויה")?.id, "soy-sauce")
        XCTAssertEqual(Catalog.shared.match("1 לימון, מיץ וגרידה")?.id, "lemon")
    }

    func testEnglishMatches() {
        XCTAssertEqual(Catalog.shared.match("2 tbsp Soy Sauce")?.id, "soy-sauce")
        XCTAssertEqual(Catalog.shared.match("3 cloves garlic, minced")?.id, "garlic")
        XCTAssertEqual(Catalog.shared.match("1 cup chicken stock")?.id, "chicken-stock")
        XCTAssertEqual(Catalog.shared.match("4 scallions, sliced")?.id, "green-onion")
        XCTAssertEqual(Catalog.shared.match("1/2 tsp red pepper flakes")?.id, "chili-flakes")
    }

    func testEveryCatalogItemHasAnImage() {
        let missing = Catalog.shared.items.filter { AppBundle.resource("IngredientImages/\($0.id).jpg") == nil }.map(\.id)
        XCTAssertEqual(missing, [])
    }
}

final class BackupTests: XCTestCase {
    func testSeedPackImport() throws {
        let json = """
        {"format":"seed","recipes":[{"index":0,"id":"x1","is_recipe":true,"title_he":"מרק עדשים","category":"מרקים","tags":[],
        "ingredients":["1 כוס עדשים"],"steps":["מבשלים"],"completeness":"full","origin":"album"}],"media":{}}
        """
        let lib = try Backup.read(Data(json.utf8))
        XCTAssertEqual(lib.recipes.count, 1)
        XCTAssertEqual(lib.recipes.first?.title, "מרק עדשים")
    }

    func testRoundTrip() throws {
        var lib = Library()
        lib.recipes = [Recipe(title: "סלט", ingredients: ["1 מלפפון"], steps: ["חותכים"])]
        let u = try Backup.export(lib)
        let back = try Backup.read(Data(contentsOf: u))
        XCTAssertEqual(back.recipes.map(\.title), ["סלט"])
        var cur = Library()
        XCTAssertEqual(Backup.restore(back, into: &cur), 1)
        XCTAssertEqual(Backup.restore(back, into: &cur), 0)
    }

    func testRestoreReplacesEmptyLibrary() {
        var incoming = Library()
        incoming.recipes = [Recipe(id: "a", title: "A")]
        incoming.grocery = [GroceryItem(text: "2 ביצים", name: "ביצים", aisle: "other")]
        incoming.plan = [PlanEntry(day: "2026-01-01", meal: "ערב", recipeID: "a")]
        incoming.pantry = ["שום"]
        incoming.unitSystem = .metric
        var cur = Library()
        XCTAssertEqual(Backup.restore(incoming, into: &cur), 1)
        XCTAssertEqual(cur.grocery.count, 1)
        XCTAssertEqual(cur.plan.count, 1)
        XCTAssertEqual(cur.pantry, ["שום"])
        XCTAssertEqual(cur.unitSystem, .metric)
        XCTAssertTrue(cur.seenOnboarding)
    }

    func testRestoreMergesFolderRecipeIDs() {
        var cur = Library()
        cur.recipes = [Recipe(id: "a", title: "A")]
        cur.folders = [Folder(name: "מרקים", recipeIDs: ["a"])]
        var incoming = Library()
        incoming.recipes = [Recipe(id: "a", title: "A"), Recipe(id: "b", title: "B")]
        incoming.folders = [Folder(name: "מרקים", recipeIDs: ["a", "b"])]
        XCTAssertEqual(Backup.restore(incoming, into: &cur), 1)
        XCTAssertEqual(cur.folders.count, 1)
        XCTAssertEqual(cur.folders[0].recipeIDs, ["a", "b"])
    }

    func testMediaNameValidation() {
        XCTAssertTrue(Container.isSafeMediaName("media/abc-1.jpg"))
        XCTAssertTrue(Container.isSafeMediaName("media/@user.jpg"))
        XCTAssertFalse(Container.isSafeMediaName("media/../library.json"))
        XCTAssertFalse(Container.isSafeMediaName("../x.jpg"))
        XCTAssertFalse(Container.isSafeMediaName("media/a/b.jpg"))
        XCTAssertNil(Container.mediaURL("/etc/passwd"))
    }

    func testTolerantDecoding() throws {
        let json = #"{"recipes":[{"id":"x","title":"t"}],"folders":[{"name":"f"}]}"#
        let lib = try Container.decoder.decode(Library.self, from: Data(json.utf8))
        XCTAssertEqual(lib.recipes.first?.title, "t")
        XCTAssertEqual(lib.folders.first?.name, "f")
        XCTAssertEqual(lib.unitSystem, .original)
    }
}

final class SubstitutionTests: XCTestCase {
    func testTableCoversCatalog() {
        let ids = Set(Catalog.shared.items.map(\.id)).subtracting(["water"])
        let missing = ids.filter { !Subs.shared.has($0) }
        XCTAssertTrue(missing.isEmpty, "no swaps for \(missing.sorted())")
    }
}
