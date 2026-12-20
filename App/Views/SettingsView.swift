import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(Store.self) private var store
    @State private var key = Secrets.claudeKey ?? ""
    @State private var showKey = false
    @State private var model = SharedSettings.model
    @State private var web = SharedSettings.webSearch
    @State private var consent = SharedSettings.aiConsent
    @State private var showGuide = false
    @State private var importing = false
    @State private var confirmReset = false
    @State private var exportURL: URL?

    private let models: [(String, String)] = [
        ("claude-opus-5-5", "Opus 5.5 (מדויק)"),
        ("claude-sonnet-5-5", "Sonnet 5.5 (מהיר)"),
        ("claude-haiku-5-5", "Haiku 5.5 (זול)"),
    ]

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 12) {
                        AppMark(size: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("המתכונים שלי").font(.app(24, .semibold))
                            (Text("\(store.recipes.count) מתכונים") + Text(" · ") + Text("\(store.lib.folders.count) תיקיות") + Text(" · ") + Text("בושלו \(store.recipes.map(\.cookedCount).reduce(0, +)) פעמים"))
                                .font(.app(13)).foregroundStyle(Color.ink2)
                        }
                    }
                    .padding(.top, 8)

                    group("ייבוא אוטומטי") {
                        Toggle(isOn: $consent) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("שליחת תוכן ל-Claude לחילוץ מתכונים").font(.app(15, .medium))
                                Text("רק מה שאתם משתפים: קישור, טקסט או תמונה. נשלח ל-Anthropic דרך המפתח שלכם.").font(.app(12)).foregroundStyle(Color.ink2)
                            }
                        }
                        .tint(Color.brand).onChange(of: consent) { _, v in SharedSettings.aiConsent = v; if v { store.processQueue() } }
                        divider
                        VStack(alignment: .leading, spacing: 10) {
                            Text("מפתח Claude API").font(.app(15, .semibold))
                            HStack(spacing: 8) {
                                Group {
                                    if showKey { TextField("sk-ant-…", text: $key) } else { SecureField("sk-ant-…", text: $key) }
                                }
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .environment(\.layoutDirection, .leftToRight)
                                Button { showKey.toggle() } label: { Image(systemName: showKey ? "eye.slash" : "eye").foregroundStyle(Color.ink2) }
                            }
                            .padding(.horizontal, 14).frame(height: 46).background(RoundedRectangle(cornerRadius: 12).fill(Color.field))
                            .onSubmit { saveKey() }
                            HStack {
                                (Secrets.claudeKey == nil ? Text("לא הוגדר מפתח: ייבוא מקישורים ותמונות לא יעבוד.") : Text("המפתח שמור במחזיק המפתחות של המכשיר."))
                                    .font(.app(12)).foregroundStyle(Secrets.claudeKey == nil ? Color.brand : Color.ink2)
                                Spacer()
                                Button("שמירה") { saveKey() }.font(.app(14, .semibold)).tint(Color.brand)
                            }
                        }
                        divider
                        HStack {
                            Text("מודל").font(.app(15, .medium))
                            Spacer()
                            Menu {
                                Picker("מודל", selection: $model) { ForEach(models, id: \.0) { Text(LocalizedStringKey($0.1)).tag($0.0) } }
                            } label: {
                                HStack(spacing: 4) { Text(LocalizedStringKey(models.first { $0.0 == model }?.1 ?? model)); Image(systemName: "chevron.up.chevron.down") }
                                    .font(.app(14)).foregroundStyle(Color.ink2)
                            }
                            .onChange(of: model) { _, v in SharedSettings.model = v }
                        }
                        divider
                        Toggle(isOn: $web) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("חיפוש ברשת להשלמת מתכון").font(.app(15, .medium))
                                Text("כשהפוסט לא כולל כמויות, מחפש את המתכון המלא באתר המקור").font(.app(12)).foregroundStyle(Color.ink2)
                            }
                        }
                        .tint(Color.brand).onChange(of: web) { _, v in SharedSettings.webSearch = v }
                        divider
                        Button { showGuide = true } label: { row("איך שומרים מאינסטגרם", "camera") }
                    }

                    group("תצוגה") {
                        HStack {
                            Text("יחידות מידה").font(.app(15, .medium))
                            Spacer()
                            Picker("יחידות", selection: $store.lib.unitSystem) {
                                ForEach(UnitSystem.allCases, id: \.self) { Text($0.label).tag($0) }
                            }
                            .pickerStyle(.segmented).frame(width: 210)
                            .onChange(of: store.lib.unitSystem) { _, _ in store.save() }
                        }
                    }

                    group("נתונים") {
                        Button { exportData() } label: { row("ייצוא גיבוי מלא (כולל תמונות)", "square.and.arrow.up") }
                        divider
                        Button { importing = true } label: { row("ייבוא מגיבוי", "square.and.arrow.down") }
                        divider
                        Button { confirmReset = true } label: { row("מחיקת כל הנתונים", "arrow.counterclockwise", destructive: true) }
                    }

                    group("אודות") {
                        Link(destination: URL(string: "https://0feklevy.github.io/savr/privacy.html")!) { row("מדיניות פרטיות", "hand.raised") }
                        divider
                        Link(destination: URL(string: "https://0feklevy.github.io/savr/")!) { row("תמיכה ויצירת קשר", "questionmark.circle") }
                        divider
                        HStack { Text("גרסה").font(.app(15, .medium)); Spacer(); Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "").foregroundStyle(Color.ink2) }
                    }

                    Text("עלות משוערת לייבוא אחד: כ־5–15 סנט, לפי אורך הפוסט והמודל.").font(.app(12)).foregroundStyle(Color.ink3)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 16).padding(.bottom, 100)
            }
            .background(Color(hex: 0xF7F7F8))
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showGuide) { ShareGuideView().presentationDetents([.large]).presentationCornerRadius(24) }
            .sheet(item: $exportURL) { u in ActivitySheet(items: [u]).presentationDetents([.medium, .large]) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { res in
                if case .success(let u) = res { importData(u) }
            }
            .confirmationDialog("למחוק את כל הנתונים?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("מחיקה", role: .destructive) { reset() }
                Button("ביטול", role: .cancel) {}
            } message: { Text("כל המתכונים, התיקיות, רשימת הקניות והתכנון יימחקו מהמכשיר. מומלץ לייצא גיבוי קודם.") }
        }
    }

    private var divider: some View { Rectangle().fill(Color.hairline).frame(height: 1) }

    private func group<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedStringKey(title)).font(.app(13, .semibold)).foregroundStyle(Color.ink2).padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 14) { c() }
                .padding(16).background(RoundedRectangle(cornerRadius: 18).fill(.white))
        }
    }

    private func row(_ t: String, _ icon: String, destructive: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).frame(width: 22)
            Text(LocalizedStringKey(t)).font(.app(15, .medium))
            Spacer()
            if !destructive { Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.ink3) }
        }
        .foregroundStyle(destructive ? Color.brand : Color.ink)
        .contentShape(Rectangle())
    }

    private func saveKey() {
        Secrets.claudeKey = key
        key = Secrets.claudeKey ?? ""
        store.showToast(key.isEmpty ? "המפתח נמחק" : "המפתח נשמר")
        if !key.isEmpty { store.processQueue() }
    }

    private func exportData() {
        store.saveNow()
        exportURL = try? Backup.export(store.lib)
    }

    private func importData(_ u: URL) {
        let ok = u.startAccessingSecurityScopedResource()
        defer { if ok { u.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: u), let l = try? Backup.read(d) else {
            store.showToast("הקובץ לא נקרא"); return
        }
        let n = Backup.restore(l, into: &store.lib)
        store.saveNow()
        let m = Backup.lastMedia
        store.showToast(m.error == nil ? "נוספו \(n) מתכונים" : "נוספו \(n) מתכונים · נשמרו \(m.saved) מתוך \(m.total) תמונות: \(m.error ?? "")")
    }

    private func reset() {
        var l = Library()
        l.seenOnboarding = true
        store.lib = l; store.saveNow()
        Container.clearImportData()
        store.refreshFromShared()
        store.showToast("הנתונים נמחקו")
    }
}

extension URL: @retroactive Identifiable { public var id: String { absoluteString } }

struct ActivitySheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
