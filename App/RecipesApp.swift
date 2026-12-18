import SwiftUI
import UserNotifications

@main
struct RecipesApp: App {
    @State private var store = Store(demo: ProcessInfo.processInfo.arguments.contains("-demo"))
    @Environment(\.scenePhase) private var phase

    init() {
        // Cook-mode timers should alert (banner + sound) even while the app is open.
        UNUserNotificationCenter.current().delegate = TimerNotificationDelegate.shared
    }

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
    @State private var showClipboard = false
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

            if showClipboard {
                ClipboardCard { text in
                    if let u = HTML.firstURL(in: text, includeSocial: true) ?? URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
                       u.scheme?.hasPrefix("http") == true, u.host != nil {
                        store.enqueue(PendingImport(kind: .url, url: u.absoluteString))
                    }
                    withAnimation { showClipboard = false }
                } close: { withAnimation { showClipboard = false } }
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

    /// "Recipe link found" card when the clipboard holds a link. Only the pattern is checked here (no paste prompt);
    /// the content is read only when the user taps the system PasteButton. Shown once per clipboard change.
    private func checkClipboard() {
        let pb = UIPasteboard.general
        let count = pb.changeCount
        guard pb.hasURLs || pb.hasStrings, count != UserDefaults.standard.integer(forKey: "lastClipboardChange") else { return }
        pb.detectPatterns(for: [.probableWebURL]) { result in
            guard case .success(let set) = result, set.contains(.probableWebURL) else { return }
            Task { @MainActor in
                UserDefaults.standard.set(count, forKey: "lastClipboardChange")
                withAnimation(.spring) { showClipboard = true }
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
    var paste: (String) -> Void
    var close: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("נמצא קישור למתכון").font(.app(15, .semibold)).foregroundStyle(Color.ink)
                Text("הדביקו כדי לייבא אותו").font(.app(12)).foregroundStyle(Color.ink2).lineLimit(2)
            }
            Spacer(minLength: 4)
            PasteButton(payloadType: String.self) { strings in if let s = strings.first { paste(s) } }
                .labelStyle(.titleAndIcon).buttonBorderShape(.capsule).tint(Color.brand)
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink2).padding(6) }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(.white))
        .shadow(color: .black.opacity(0.14), radius: 16, y: 6)
    }
}

final class TimerNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = TimerNotificationDelegate()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
