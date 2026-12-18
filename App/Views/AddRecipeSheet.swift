import SwiftUI
import PhotosUI
import VisionKit

/// Osta's "Add a recipe using…" sheet: a social tile on top, then a grid of sources.
struct AddRecipeSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var route: Route?
    @State private var photos: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var showScan = false

    enum Route: String, Identifiable { case manual, link, browser, text, folder, guide; var id: String { rawValue } }

    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Capsule().fill(Color(hex: 0xD9D9DE)).frame(width: 38, height: 5).frame(maxWidth: .infinity).padding(.top, 8)
            Text("הוספת מתכון באמצעות").font(.app(20, .semibold)).padding(.horizontal, 20)

            Button { route = .guide } label: {
                HStack(spacing: 14) {
                    HStack(spacing: -8) {
                        socialDot("camera", LinearGradient(colors: [Color(hex: 0xFEDA75), Color(hex: 0xD62976), Color(hex: 0x4F5BD5)], startPoint: .bottomLeading, endPoint: .topTrailing))
                        socialDot("music.note", LinearGradient(colors: [.black, .black], startPoint: .top, endPoint: .bottom))
                        socialDot("play.fill", LinearGradient(colors: [Color(hex: 0xFF0000), Color(hex: 0xCC0000)], startPoint: .top, endPoint: .bottom))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("שיתוף מרשתות חברתיות").font(.app(16, .semibold)).foregroundStyle(Color.ink)
                        Text("אינסטגרם, טיקטוק, יוטיוב: שתפו ← המתכונים שלי").font(.app(13)).foregroundStyle(Color.ink2).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink3)
                }
                .padding(14).frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color.tint))
            }
            .buttonStyle(PressScale()).padding(.horizontal, 20)

            LazyVGrid(columns: cols, spacing: 10) {
                tile("ידני", "square.and.pencil") { route = .manual }
                tile("קישור", "link") { route = .link }
                tile("דפדפן", "safari") { route = .browser }
                tile("סריקה", "doc.viewfinder") { showScan = true }
                tile("תמונה", "photo.on.rectangle") { showPhotos = true }
                tile("טקסט", "text.alignright") { route = .text }
            }
            .padding(.horizontal, 20)

            Button { route = .folder } label: {
                HStack { Image(systemName: "folder.badge.plus"); Text("תיקייה חדשה") }
                    .font(.app(15, .medium)).foregroundStyle(Color.ink2).frame(maxWidth: .infinity, minHeight: 40)
            }
            Spacer(minLength: 0)
        }
        .background(Color.white)
        .photosPicker(isPresented: $showPhotos, selection: $photos, maxSelectionCount: 6, matching: .images)
        .onChange(of: photos) { _, items in if !items.isEmpty { Task { await importPhotos(items) } } }
        .fullScreenCover(isPresented: $showScan) {
            DocumentScanner { images in showScan = false; if !images.isEmpty { enqueueImages(images) } }
                .ignoresSafeArea()
        }
        .sheet(item: $route) { r in
            switch r {
            case .manual: EditRecipeView(recipe: nil, onSave: { dismiss() })
            case .link: LinkImportSheet { dismiss() }.presentationDetents([.medium]).presentationCornerRadius(24)
            case .browser: BrowserImportView { dismiss() }
            case .text: TextImportSheet { dismiss() }.presentationDetents([.large]).presentationCornerRadius(24)
            case .folder: NewFolderSheet().presentationDetents([.medium]).presentationCornerRadius(24)
            case .guide: ShareGuideView().presentationDetents([.large]).presentationCornerRadius(24)
            }
        }
    }

    private func socialDot(_ icon: String, _ g: LinearGradient) -> some View {
        Image(systemName: icon).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
            .frame(width: 32, height: 32).background(Circle().fill(g)).overlay(Circle().stroke(.white, lineWidth: 2))
    }

    private func tile(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 22, weight: .medium)).foregroundStyle(Color.ink)
                Text(LocalizedStringKey(title)).font(.app(14, .medium)).foregroundStyle(Color.ink)
            }
            .frame(maxWidth: .infinity).frame(height: 84)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color.field))
        }
        .buttonStyle(PressScale())
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        var raws: [Data] = []
        for it in items { if let d = try? await it.loadTransferable(type: Data.self) { raws.append(d) } }
        photos = []
        guard !raws.isEmpty else { return }
        // Downscale straight from the data, off the main thread.
        let names = await Task.detached(priority: .userInitiated) { raws.compactMap { Self.writeInboxImage($0) } }.value
        finishImages(names)
    }

    private func enqueueImages(_ imgs: [UIImage]) {
        Task {
            let names = await Task.detached(priority: .userInitiated) {
                imgs.compactMap { img in img.jpegData(compressionQuality: 0.9).flatMap { Self.writeInboxImage($0) } }
            }.value
            finishImages(names)
        }
    }

    private func finishImages(_ names: [String]) {
        guard !names.isEmpty else { return }
        store.enqueue(PendingImport(kind: .images, imageFiles: names))
        store.showToast("מחלצים את המתכון מהתמונה…")
        dismiss()
    }

    private nonisolated static func writeInboxImage(_ raw: Data) -> String? {
        let d = Importer.downscale(raw, max: 2000)
        let n = UUID().uuidString + ".jpg"
        do { try d.write(to: Container.inboxImages.appendingPathComponent(n), options: .atomic) } catch { return nil }
        return n
    }
}

// MARK: - Link

struct LinkImportSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var done: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("ייבוא מקישור").font(.app(20, .semibold)).padding(.top, 24)
            Text("הדביקו קישור לפוסט באינסטגרם, טיקטוק, יוטיוב או לכל אתר מתכונים.").font(.app(14)).foregroundStyle(Color.ink2)
            HStack(spacing: 8) {
                TextField("https://", text: $text).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .environment(\.layoutDirection, .leftToRight).focused($focused)
                PasteButton(payloadType: String.self) { strings in if let s = strings.first { text = s } }
                    .labelStyle(.titleOnly).buttonBorderShape(.capsule).tint(Color.brand).controlSize(.small)
            }
            .padding(.horizontal, 16).frame(height: 52).background(Capsule().fill(Color.field))
            Spacer()
            Button { save() } label: { CapsuleLabel(title: "שמירת המתכון", kind: valid ? .dark : .tint) }.disabled(!valid)
        }
        .padding(.horizontal, 20).padding(.bottom, 16)
        .onAppear { focused = true }
    }
    private var url: URL? {
        guard let u = HTML.firstURL(in: text, includeSocial: true) ?? URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              u.scheme?.hasPrefix("http") == true, u.host != nil else { return nil }
        return u
    }
    private var valid: Bool { url != nil }
    private func save() {
        guard let u = url else { return }
        store.enqueue(PendingImport(kind: .url, url: u.absoluteString))
        Haptic.success(); dismiss(); done()
    }
}

// MARK: - Text

struct TextImportSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var done: () -> Void
    @State private var text = ""
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("הדביקו טקסט של מתכון (כיתוב מפוסט, הודעה, מסמך) ונסדר אותו למרכיבים ושלבים.").font(.app(14)).foregroundStyle(Color.ink2)
                TextEditor(text: $text).font(.app(16)).scrollContentBackground(.hidden)
                    .padding(12).background(RoundedRectangle(cornerRadius: 16).fill(Color.field))
                Button { store.enqueue(PendingImport(kind: .text, text: text)); Haptic.success(); dismiss(); done() } label: {
                    CapsuleLabel(title: "סידור המתכון", icon: "sparkles", kind: text.count > 20 ? .dark : .tint)
                }
                .disabled(text.count <= 20)
            }
            .padding(20)
            .navigationTitle("ייבוא מטקסט").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.tint(Color.ink) }
                ToolbarItem(placement: .primaryAction) {
                    PasteButton(payloadType: String.self) { strings in if let s = strings.first { text = s } }
                        .labelStyle(.titleOnly).tint(Color.brand)
                }
            }
        }
    }
}

// MARK: - Browser

import WebKit

struct BrowserImportView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var done: () -> Void
    @State private var address = "https://www.google.com/search?q=%D7%9E%D7%AA%D7%9B%D7%95%D7%9F"
    @State private var current: URL?
    @State private var load: URL? = URL(string: "https://www.google.com/search?q=%D7%9E%D7%AA%D7%9B%D7%95%D7%9F")
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.ink) }
                TextField("חיפוש או כתובת", text: $address).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.go).onSubmit(go)
                    .padding(.horizontal, 14).frame(height: 40).background(Capsule().fill(Color.field))
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            WebView(load: $load, current: $current)
            Button {
                guard let u = current else { return }
                store.enqueue(PendingImport(kind: .url, url: u.absoluteString)); Haptic.success(); dismiss(); done()
            } label: { CapsuleLabel(title: "שמירת המתכון מהדף הזה", icon: "plus", kind: .gradient) }
            .padding(14).disabled(current == nil)
        }
        .background(Color.white)
    }
    private func go() {
        let s = address.trimmingCharacters(in: .whitespaces)
        if s.contains("."), !s.contains(" "), let u = URL(string: s.hasPrefix("http") ? s : "https://" + s) { load = u }
        else { load = URL(string: "https://www.google.com/search?q=" + (s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s)) }
    }
}

struct WebView: UIViewRepresentable {
    @Binding var load: URL?
    @Binding var current: URL?
    func makeCoordinator() -> Coord { Coord(self) }
    func makeUIView(context: Context) -> WKWebView {
        let w = WKWebView()
        w.navigationDelegate = context.coordinator
        w.allowsBackForwardNavigationGestures = true
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) {
        if let u = load { w.load(URLRequest(url: u)); DispatchQueue.main.async { load = nil } }
    }
    final class Coord: NSObject, WKNavigationDelegate {
        var parent: WebView
        init(_ p: WebView) { parent = p }
        func webView(_ w: WKWebView, didFinish navigation: WKNavigation!) {
            let u = w.url
            DispatchQueue.main.async { self.parent.current = (u?.host?.contains("google.") == true) ? nil : u }
        }
    }
}

// MARK: - Scanner

struct DocumentScanner: UIViewControllerRepresentable {
    var finish: ([UIImage]) -> Void
    func makeCoordinator() -> Coord { Coord(finish) }
    func makeUIViewController(context: Context) -> UIViewController {
        guard VNDocumentCameraViewController.isSupported else {
            let c = UIHostingController(rootView: VStack(spacing: 16) {
                Text("הסריקה אינה זמינה במכשיר הזה").font(.app(17, .semibold))
                Button("סגירה") { finish([]) }
            })
            return c
        }
        let v = VNDocumentCameraViewController()
        v.delegate = context.coordinator
        return v
    }
    func updateUIViewController(_ vc: UIViewController, context: Context) {}
    final class Coord: NSObject, VNDocumentCameraViewControllerDelegate {
        let finish: ([UIImage]) -> Void
        init(_ f: @escaping ([UIImage]) -> Void) { finish = f }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            finish((0..<min(scan.pageCount, 6)).map { scan.imageOfPage(at: $0) })
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { finish([]) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError e: Error) { finish([]) }
    }
}

// MARK: - Share guide

struct ShareGuideView: View {
    @Environment(\.dismiss) private var dismiss
    private let steps: [(String, String, String)] = [
        ("1", "פותחים את הפוסט או הריל", "באינסטגרם, טיקטוק, יוטיוב או בכל אתר."),
        ("2", "לוחצים על שיתוף", "באינסטגרם: סמל המטוס ← \"שיתוף ל…\" (או \"עוד\")."),
        ("3", "בוחרים \"המתכונים שלי\"", "בפעם הראשונה: גוללים עד הסוף ← \"עוד\" ← מוסיפים למועדפים."),
        ("4", "וזהו", "המתכון, המרכיבים והתמונה נשמרים אוטומטית. אפשר להמשיך לגלול."),
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("איך שומרים מאינסטגרם").font(.app(22, .bold))
                Spacer()
                Button { dismiss() } label: { CircleIcon(system: "xmark", size: 32) }
            }
            .padding(.top, 24)
            ForEach(steps, id: \.0) { s in
                HStack(alignment: .top, spacing: 14) {
                    Text(s.0).font(.app(15, .bold)).foregroundStyle(.white).frame(width: 30, height: 30).background(Circle().fill(LinearGradient.brand))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(LocalizedStringKey(s.1)).font(.app(16, .semibold))
                        Text(LocalizedStringKey(s.2)).font(.app(14)).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text("טיפ: אם העתקתם קישור, האפליקציה תציע לשמור אותו כשתפתחו אותה.").font(.app(13)).foregroundStyle(Color.ink2)
                .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 14).fill(Color.tint))
            Spacer()
            if let u = URL(string: "instagram://app") {
                Link(destination: u) { CapsuleLabel(title: "פתיחת אינסטגרם", icon: "camera", kind: .gradient) }
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 16)
    }
}
