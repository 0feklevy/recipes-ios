import SwiftUI

/// Built-in swap table (Resources/Seed/substitutions.json), keyed by catalog id.
final class Subs {
    struct Opt: Codable, Hashable { var name: String; var ratio: String; var how: String; var impact: String; var benefit: String? }
    struct Entry: Codable { var missing: [Opt]; var healthier: [Opt] }
    static let shared = Subs()
    let table: [String: Entry]
    init() {
        if let u = AppBundle.resource(AppLang.isHebrew ? "Seed/substitutions.json" : "Seed/substitutions.en.json") ?? AppBundle.resource("Seed/substitutions.json"), let d = try? Data(contentsOf: u),
           let t = try? JSONDecoder().decode([String: Entry].self, from: d) { table = t } else { table = [:] }
    }
    func has(_ id: String?) -> Bool { id.flatMap { table[$0] } != nil }
    func entry(_ id: String?) -> Entry? { id.flatMap { table[$0] } }
}

/// One option, from either source, ready to show.
struct SwapOption: Hashable {
    var name: String
    var amount: String
    var how: String
    var impact: String
    var benefit: String?
}

struct SubstitutionSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let recipeID: String
    let line: String
    @State private var mode = 0        // 0 missing, 1 healthier
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        let r = store.recipe(recipeID)
        let cat = Catalog.shared.match(line)
        let smart = r?.substitutions?.items.first { $0.ingredient == line }
        let builtIn = Subs.shared.entry(cat?.id)
        let missing: [SwapOption] = smart?.missing.map { SwapOption(name: $0.name, amount: $0.amount, how: $0.how, impact: $0.impact, benefit: $0.benefit) }
            ?? builtIn?.missing.map { SwapOption(name: $0.name, amount: $0.ratio, how: $0.how, impact: $0.impact, benefit: $0.benefit) } ?? []
        let healthier: [SwapOption] = smart?.healthier.map { SwapOption(name: $0.name, amount: $0.amount, how: $0.how, impact: $0.impact, benefit: $0.benefit) }
            ?? builtIn?.healthier.map { SwapOption(name: $0.name, amount: $0.ratio, how: $0.how, impact: $0.impact, benefit: $0.benefit) } ?? []
        let list = mode == 0 ? missing : healthier

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        IngredientThumb(item: cat, size: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(cat?.name ?? IngredientLine(line).name).font(.app(20, .semibold))
                            Text(line).font(.app(14)).foregroundStyle(Color.ink2).lineLimit(2)
                        }
                    }
                    if let role = smart?.role {
                        Text("התפקיד במנה: \(role)").font(.app(14)).foregroundStyle(Color.ink2).padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 12).fill(Color.tint))
                    }
                    HStack(spacing: 8) {
                        modeButton("אין לי את זה", 0, count: missing.count)
                        modeButton("גרסה בריאה יותר", 1, count: healthier.count)
                    }
                    if list.isEmpty {
                        (mode == 1 ? Text("המרכיב הזה כבר בריא, או שהחלפה תפגע במנה.") : Text("אין תחליף מוכן למרכיב הזה."))
                            .font(.app(15)).foregroundStyle(Color.ink2).padding(.vertical, 8)
                    }
                    ForEach(list, id: \.self) { o in
                        SwapCard(option: o, healthy: mode == 1) { apply(o) }
                    }
                    if smart == nil {
                        smartButton
                    } else {
                        Label("מותאם למתכון הזה", systemImage: "sparkles").font(.app(13)).foregroundStyle(Color.ink3)
                    }
                }
                .padding(20)
            }
            .navigationTitle("תחליפים").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.tint(.ink) } }
        }
    }

    private var smartButton: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { Task { await loadSmart() } } label: {
                HStack {
                    if loading { ProgressView().tint(.white) } else { Image(systemName: "sparkles") }
                    (loading ? Text("מתאים למתכון…") : Text("התאמה חכמה למתכון הזה")).font(.app(16, .semibold))
                }
                .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(Capsule().fill(LinearGradient.brand))
            }
            .disabled(loading)
            Text("Claude בודק את התפקיד של כל מרכיב במנה ונותן כמויות מדויקות למתכון.").font(.app(12)).foregroundStyle(Color.ink3)
            if let error { Text(error).font(.app(13)).foregroundStyle(Color.brand) }
        }
        .padding(.top, 6)
    }

    private func modeButton(_ t: String, _ i: Int, count: Int) -> some View {
        Button { withAnimation(.snappy) { mode = i } } label: {
            HStack(spacing: 6) {
                Image(systemName: i == 0 ? "questionmark.circle" : "leaf").font(.system(size: 13, weight: .semibold))
                Text(LocalizedStringKey(t)).font(.app(14, .semibold))
                if count > 0 { Text("\(count)").font(.app(12, .semibold)).opacity(0.7) }
            }
            .frame(maxWidth: .infinity).frame(height: 40)
            .foregroundStyle(mode == i ? .white : Color.ink)
            .background(Capsule().fill(mode == i ? Color.dark : Color.field))
        }
    }

    private func loadSmart() async {
        guard let r = store.recipe(recipeID) else { return }
        guard SharedSettings.aiConsent else { error = ImportError.noConsent.localizedDescription; return }
        guard let key = Secrets.claudeKey else { error = ImportError.noKey.localizedDescription; return }
        loading = true; error = nil
        do {
            let s = try await Claude.substitutions(for: r, key: key)
            if var cur = store.recipe(recipeID) { cur.substitutions = s; store.update(cur) }
        } catch { self.error = error.localizedDescription }
        loading = false
    }

    /// Writes the swap into the recipe (keeps the original in parentheses) so the list, grocery and cook mode follow it.
    private func apply(_ o: SwapOption) {
        guard var r = store.recipe(recipeID), let i = r.ingredients.firstIndex(of: line) else { return }
        let g = IngredientLine(line).group
        let amountLooksLikeLine = o.amount.contains(o.name)
        let body = amountLooksLikeLine ? o.amount : "\(o.name) (\(o.amount))"
        let newLine = (g.map { "\($0): " } ?? "") + String(localized: "\(body) — במקום \(IngredientLine(line).name)")
        r.ingredients[i] = newLine
        let note = String(localized: "הוחלף: \(line) ← \(o.name). \(o.how)")
        r.personalNote = [r.personalNote, note].compactMap { $0 }.joined(separator: "\n")
        store.update(r)
        store.showToast("ההחלפה נשמרה במתכון")
        Haptic.success()
        dismiss()
    }
}

struct SwapCard: View {
    var option: SwapOption
    var healthy: Bool
    var apply: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(option.name).font(.app(17, .semibold))
                Spacer()
                if let b = option.benefit, healthy {
                    Text(b).font(.app(12, .semibold)).foregroundStyle(Color.good).padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(Color.good.opacity(0.1))).lineLimit(2)
                }
            }
            Label(option.amount, systemImage: "scalemass").font(.app(14, .medium)).foregroundStyle(Color.ink)
            Text(option.how).font(.app(14)).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "info.circle").font(.system(size: 12)).padding(.top, 2)
                Text(option.impact).font(.app(13)).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Color.ink3)
            Button(action: apply) {
                Text("החלפה במתכון").font(.app(14, .semibold)).foregroundStyle(Color.ink)
                    .padding(.horizontal, 16).frame(height: 36).background(Capsule().stroke(Color(hex: 0xE2E2E2)))
            }
            .padding(.top, 2)
        }
        .padding(16).card()
    }
}

/// All ingredients with their best swaps, plus the recipe-wide tip.
struct AllSubstitutionsSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let recipeID: String
    @State private var mode = 0
    @State private var loading = false
    @State private var error: String?
    @State private var open: String?

    var body: some View {
        let r = store.recipe(recipeID)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        seg("חסר לי מרכיב", 0); seg("גרסה בריאה יותר", 1)
                    }
                    if let tip = r?.substitutions?.whole_recipe_tip, mode == 1 {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "leaf.fill").foregroundStyle(Color.good)
                            Text(tip).font(.app(15)).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(Color.good.opacity(0.08)))
                    }
                    if r?.substitutions == nil {
                        Button { Task { await loadSmart() } } label: {
                            HStack {
                                if loading { ProgressView().tint(.white) } else { Image(systemName: "sparkles") }
                                (loading ? Text("מנתח את המתכון…") : Text("התאמה חכמה לכל המתכון")).font(.app(16, .semibold))
                            }
                            .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(Capsule().fill(LinearGradient.brand))
                        }
                        .disabled(loading)
                        if let error { Text(error).font(.app(13)).foregroundStyle(Color.brand) }
                    }
                    ForEach(r?.ingredients ?? [], id: \.self) { line in
                        row(line, r: r)
                    }
                }
                .padding(20)
            }
            .navigationTitle("החלפת מרכיבים").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.tint(.ink) } }
            .sheet(item: Binding(get: { open.map { IdentStr(id: $0) } }, set: { open = $0?.id })) { s in
                SubstitutionSheet(recipeID: recipeID, line: s.id).presentationDetents([.medium, .large])
            }
        }
    }

    @ViewBuilder private func row(_ line: String, r: Recipe?) -> some View {
        let cat = Catalog.shared.match(line)
        let smart = r?.substitutions?.items.first { $0.ingredient == line }
        let first: String? = mode == 0
            ? (smart?.missing.first?.name ?? Subs.shared.entry(cat?.id)?.missing.first?.name)
            : (smart?.healthier.first?.name ?? Subs.shared.entry(cat?.id)?.healthier.first?.name)
        if first != nil || mode == 0 {
            Button { open = line } label: {
                HStack(spacing: 12) {
                    IngredientThumb(item: cat, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(cat?.name ?? IngredientLine(line).name).font(.app(15, .semibold)).foregroundStyle(Color.ink)
                        if let f = first {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.left.arrow.right").font(.system(size: 10, weight: .bold))
                                Text(f).lineLimit(1)
                            }
                            .font(.app(13)).foregroundStyle(mode == 1 ? Color.good : Color.ink2)
                        } else {
                            Text("אין תחליף מוכן").font(.app(13)).foregroundStyle(Color.ink3)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.ink3)
                }
                .padding(12).card(radius: 14)
            }
        }
    }

    private func seg(_ t: String, _ i: Int) -> some View {
        Button { withAnimation(.snappy) { mode = i } } label: {
            Text(LocalizedStringKey(t)).font(.app(14, .semibold)).frame(maxWidth: .infinity).frame(height: 40)
                .foregroundStyle(mode == i ? .white : Color.ink).background(Capsule().fill(mode == i ? Color.dark : Color.field))
        }
    }

    private func loadSmart() async {
        guard let r = store.recipe(recipeID) else { return }
        guard SharedSettings.aiConsent else { error = ImportError.noConsent.localizedDescription; return }
        guard let key = Secrets.claudeKey else { error = ImportError.noKey.localizedDescription; return }
        loading = true; error = nil
        do {
            let s = try await Claude.substitutions(for: r, key: key)
            if var cur = store.recipe(recipeID) { cur.substitutions = s; store.update(cur) }
        } catch { self.error = error.localizedDescription }
        loading = false
    }
}
