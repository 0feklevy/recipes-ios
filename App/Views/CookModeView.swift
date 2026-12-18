import SwiftUI
import UserNotifications

struct CookTimer: Identifiable, Hashable {
    var id = UUID()
    var label: String
    var end: Date
    var total: TimeInterval
}

struct CookModeView: View {
    var recipe: Recipe
    var factor: Double
    var system: UnitSystem
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var timers: [CookTimer] = []
    @State private var showIngredients = false
    @State private var now = Date()
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            header
            TabView(selection: $step) {
                ForEach(Array(recipe.steps.enumerated()), id: \.offset) { i, s in
                    stepPage(i, s).tag(i)
                }
                donePage.tag(recipe.steps.count)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.snappy, value: step)
            if !timers.isEmpty { timerTray }
            footer
        }
        .background(Color.white)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onReceive(tick) { now = $0 }
        .sheet(isPresented: $showIngredients) {
            NavigationStack {
                List(recipe.ingredients, id: \.self) { l in
                    let p = IngredientLine(l); let (q, n) = Quantity.render(p, factor: factor, system: system)
                    HStack(spacing: 12) {
                        IngredientThumb(item: Catalog.shared.match(l), size: 40)
                        (Text(q.map { qtyIso($0) + " " } ?? "").bold() + Text(n)).font(.app(16))
                    }
                }
                .listStyle(.plain).navigationTitle("כל המרכיבים").navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink).frame(width: 36, height: 36).background(Circle().fill(Color.field)) }
                Spacer()
                Text(recipe.title).font(.app(15, .semibold)).lineLimit(1)
                Spacer()
                Button { showIngredients = true } label: { Image(systemName: "list.bullet").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.ink).frame(width: 36, height: 36).background(Circle().fill(Color.field)) }
            }
            HStack(spacing: 4) {
                ForEach(0..<max(1, recipe.steps.count), id: \.self) { i in
                    Capsule().fill(i <= step ? Color.dark : Color.fill).frame(height: 4)
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
    }

    private func stepPage(_ i: Int, _ s: String) -> some View {
        let text = Quantity.convertTemperatures(s, system: system)
        let used = ingredients(for: s)
        let found = durations(in: s)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("שלב \(i + 1) מתוך \(recipe.steps.count)").font(.app(15, .semibold)).foregroundStyle(Color.brand)
                Text(text).font(.app(27, .medium)).foregroundStyle(Color.ink).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
                if !found.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(found, id: \.1) { secs, label in
                            Button { start(secs, label: String(localized: "שלב \(i + 1): \(label)")) } label: {
                                HStack(spacing: 6) { Image(systemName: "timer"); Text("טיימר \(label)") }
                                    .font(.app(15, .semibold)).foregroundStyle(.white).padding(.horizontal, 16).frame(height: 40)
                                    .background(Capsule().fill(LinearGradient.brand))
                            }
                        }
                    }
                }
                if !used.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("מרכיבים לשלב הזה").font(.app(15, .semibold)).foregroundStyle(Color.ink2)
                        ForEach(used, id: \.self) { l in
                            let p = IngredientLine(l); let (q, n) = Quantity.render(p, factor: factor, system: system)
                            HStack(spacing: 12) {
                                IngredientThumb(item: Catalog.shared.match(l), size: 44)
                                (Text(q.map { qtyIso($0) + " " } ?? "").font(.app(17, .semibold)) + Text(n).font(.app(17)))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(16).background(RoundedRectangle(cornerRadius: 16).fill(Color.tint))
                }
            }
            .padding(20)
        }
    }

    private var donePage: some View {
        VStack(spacing: 18) {
            Spacer()
            Text("🍽️").font(.system(size: 64))
            Text("בתיאבון!").font(.app(30, .semibold))
            Text("סיימת את כל השלבים.").font(.app(16)).foregroundStyle(Color.ink2)
            Button { dismiss() } label: { CapsuleLabel(title: "סיום", kind: .dark) }.padding(.horizontal, 40)
            Spacer()
        }
    }

    private var timerTray: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(timers) { t in
                    let left = max(0, t.end.timeIntervalSince(now))
                    HStack(spacing: 8) {
                        ZStack {
                            Circle().stroke(Color.fill, lineWidth: 4)
                            Circle().trim(from: 0, to: left / t.total).stroke(left == 0 ? Color.good : Color.brand, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                        }.frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            (left == 0 ? Text("הזמן נגמר") : Text(clock(left))).font(.system(size: 16, weight: .semibold).monospacedDigit())
                            Text(t.label).font(.app(11)).foregroundStyle(Color.ink2).lineLimit(1)
                        }
                        Button { cancel(t) } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.ink2) }
                    }
                    .padding(.horizontal, 12).frame(height: 52).background(Capsule().fill(.white)).overlay(Capsule().stroke(Color.stroke))
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 8)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button { step = max(0, step - 1) } label: { CapsuleLabel(title: "הקודם", kind: .outline) }.disabled(step == 0).opacity(step == 0 ? 0.4 : 1)
            Button { if step < recipe.steps.count { step += 1 } else { dismiss() } } label: {
                CapsuleLabel(title: step >= recipe.steps.count - 1 ? "סיום" : "הבא", kind: .dark)
            }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
    }

    // MARK: helpers

    private func ingredients(for step: String) -> [String] {
        let s = Search.norm(step)
        return recipe.ingredients.filter { l in
            if let c = Catalog.shared.match(l) {
                if s.contains(Search.norm(c.he)) || s.contains(Search.norm(c.name)) { return true }
                return c.kw.contains { $0.count > 2 && s.contains(Search.norm($0)) }
            }
            let first = IngredientLine(l).name.split(separator: " ").first.map(String.init) ?? ""
            return first.count > 2 && s.contains(Search.norm(first))
        }
    }

    /// "10 דקות", "3–4 דקות", "שעה", "חצי שעה", "1.5 שעות", "20 minutes"
    func durations(in s: String) -> [(TimeInterval, String)] {
        var out: [(TimeInterval, String)] = []
        let re = try! NSRegularExpression(pattern: "(\\d+(?:[.,]\\d+)?)(?:\\s?[–-]\\s?(\\d+(?:[.,]\\d+)?))?\\s?(דקות|דקה|דק׳|שעות|שעה|שניות|minutes|minute|mins|min|hours|hour)")
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let a = Range(m.range(at: 1), in: s), let u = Range(m.range(at: 3), in: s) else { continue }
            var v = Double(s[a].replacingOccurrences(of: ",", with: ".")) ?? 0
            if let b = Range(m.range(at: 2), in: s), let hi = Double(s[b].replacingOccurrences(of: ",", with: ".")) { v = hi }
            let unit = String(s[u])
            let mult: Double = unit.hasPrefix("שע") || unit.hasPrefix("hour") ? 3600 : unit.hasPrefix("שני") ? 1 : 60
            let secs = v * mult
            if secs >= 30 && secs <= 6 * 3600 && !out.contains(where: { $0.0 == secs }) {
                out.append((secs, String(s[Range(m.range, in: s)!])))
            }
        }
        if s.contains("חצי שעה") && !out.contains(where: { $0.0 == 1800 }) { out.append((1800, "חצי שעה")) }
        return out
    }

    private func start(_ secs: TimeInterval, label: String) {
        let t = CookTimer(label: label, end: Date().addingTimeInterval(secs), total: secs)
        timers.append(t)
        Haptic.tap()
        let c = UNUserNotificationCenter.current()
        c.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            guard ok else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "הטיימר נגמר"); content.body = "\(recipe.title) · \(label)"; content.sound = .default
            c.add(UNNotificationRequest(identifier: t.id.uuidString, content: content,
                                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: secs, repeats: false)))
        }
    }
    private func cancel(_ t: CookTimer) {
        timers.removeAll { $0.id == t.id }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [t.id.uuidString])
    }
    private func clock(_ s: TimeInterval) -> String {
        let i = Int(s.rounded(.up)); let h = i / 3600, m = (i % 3600) / 60, sec = i % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
