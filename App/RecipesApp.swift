import SwiftUI

@main
struct RecipesApp: App {
    @State private var store = Store(demo: ProcessInfo.processInfo.arguments.contains("-demo"))
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.light)
                .tint(.brand)
                .onOpenURL { url in handle(url) }
                .onChange(of: phase) { _, p in
                    if p == .active { store.processQueue() }
                    if p == .background { store.saveNow() }
                }
        }
    }

    /// mataconim://import?url=…  (also used by the share extension's "open app" button)
    private func handle(_ url: URL) {
        guard url.scheme == "mataconim" else { return }
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if url.host == "import", let s = q.first(where: { $0.name == "url" })?.value {
            store.enqueue(PendingImport(kind: .url, url: s))
        }
        store.processQueue()
    }
}

enum Tab: Hashable { case home, plan, grocery, settings }

struct RootView: View {
    @Environment(Store.self) private var store
    @State private var tab: Tab = .home
    @State private var showAdd = false
    @State private var clipboardURL: URL?
    @State private var addPreset: AddPreset?

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $tab) {
                HomeView(showAdd: $showAdd).tag(Tab.home)
                    .tabItem { Image(systemName: tab == .home ? "house.fill" : "house").accessibilityLabel(Text("בית")) }
                PlannerView().tag(Tab.plan)
                    .tabItem { Image(systemName: "calendar").accessibilityLabel(Text("תכנון ארוחות")) }
                GroceryView().tag(Tab.grocery)
                    .tabItem { Image(systemName: tab == .grocery ? "cart.fill" : "cart").accessibilityLabel(Text("רשימת קניות")) }
                SettingsView().tag(Tab.settings)
                    .tabItem { Image(systemName: tab == .settings ? "person.crop.circle.fill" : "person.crop.circle").accessibilityLabel(Text("הגדרות")) }
            }
            .tint(.brand)

            if let u = clipboardURL {
                ClipboardCard(url: u) {
                    store.enqueue(PendingImport(kind: .url, url: u.absoluteString))
                    withAnimation { clipboardURL = nil }
                } close: { withAnimation { clipboardURL = nil } }
                .padding(.horizontal, 12).padding(.bottom, 58)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if let t = store.toast {
                ToastView(text: t).padding(.bottom, 96).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .fullScreenCover(isPresented: Binding(get: { !store.lib.seenOnboarding }, set: { _ in })) {
            OnboardingView().environment(store)
        }
        .sheet(isPresented: $showAdd) {
            AddRecipeSheet().presentationDetents([.height(470)]).presentationCornerRadius(24)
        }
        .task { checkClipboard(); if demoScreen != nil { applyDemo() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in checkClipboard() }
        .onAppear { setupTabBar() }
    }

    private var demoScreen: String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-screen"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
    private func applyDemo() {
        switch demoScreen {
        case "plan": tab = .plan
        case "grocery": tab = .grocery
        case "settings": tab = .settings
        case "add": showAdd = true
        default: break
        }
    }

    /// Osta-style "Recipe link found" card when the clipboard holds a link (only checks the pattern, no paste prompt).
    private func checkClipboard() {
        guard UIPasteboard.general.hasURLs || UIPasteboard.general.hasStrings else { return }
        UIPasteboard.general.detectPatterns(for: [.probableWebURL]) { result in
            guard case .success(let set) = result, set.contains(.probableWebURL) else { return }
            Task { @MainActor in
                guard let s = UIPasteboard.general.string ?? UIPasteboard.general.url?.absoluteString,
                      let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)),
                      ["instagram.com", "tiktok.com", "youtube.com", "youtu.be"].contains(where: { u.host?.contains($0) == true }) || u.pathExtension.isEmpty,
                      !store.lib.recipes.contains(where: { $0.permalink?.hasPrefix(u.absoluteString.components(separatedBy: "?")[0]) == true }),
                      UserDefaults.standard.string(forKey: "lastClipboard") != u.absoluteString else { return }
                UserDefaults.standard.set(u.absoluteString, forKey: "lastClipboard")
                withAnimation(.spring) { clipboardURL = u }
            }
        }
    }

    private func setupTabBar() {
        let a = UITabBarAppearance()
        a.configureWithOpaqueBackground()
        a.backgroundColor = .white
        a.shadowColor = UIColor(white: 0.9, alpha: 1)
        UITabBar.appearance().standardAppearance = a
        UITabBar.appearance().scrollEdgeAppearance = a
    }
}

enum AddPreset: Hashable { case link, text, photo, manual }

struct ClipboardCard: View {
    var url: URL
    var paste: () -> Void
    var close: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("נמצא קישור למתכון").font(.app(15, .semibold)).foregroundStyle(Color.ink)
                Text(url.absoluteString).font(.app(12)).foregroundStyle(Color.ink2).lineLimit(2).environment(\.layoutDirection, .leftToRight)
            }
            Spacer(minLength: 4)
            Button(action: paste) { CapsuleLabel(title: "ייבוא", kind: .brand, height: 38, full: false) }
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink2).padding(6) }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(.white))
        .shadow(color: .black.opacity(0.14), radius: 16, y: 6)
    }
}
