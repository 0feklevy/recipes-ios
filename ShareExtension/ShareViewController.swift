import UIKit
import SwiftUI
import UniformTypeIdentifiers

/// Share sheet entry: saves the shared link / text / images to the App Group queue, then (when a key and consent
/// exist) extracts the recipe right here so it is ready when the app opens. The app picks up anything unfinished.
final class ShareViewController: UIViewController {
    private let model = ShareModel()
    private var work: Task<Void, Never>?
    private static let leaseSeconds: TimeInterval = 600

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let host = UIHostingController(rootView: ShareCard(model: model, close: { [weak self] in self?.finish() }))
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)
        work = Task { await collect() }
    }

    private func finish() {
        work?.cancel()
        // Closed mid-extraction: hand the item back to the app right away instead of waiting for the lease.
        if let id = model.itemID {
            Container.updateQueue { q in
                if let i = q.firstIndex(where: { $0.id == id }), q[i].status == .working, q[i].leaseOwner == "ext" {
                    q[i].status = .queued; q[i].leaseUntil = nil; q[i].leaseOwner = nil
                }
            }
        }
        extensionContext?.completeRequest(returningItems: nil)
    }

    /// Gives the item back to the app, but only while the extension still owns the lease.
    private static func release(_ id: String) {
        Container.updateQueue { q in
            if let i = q.firstIndex(where: { $0.id == id }), q[i].leaseOwner == "ext" {
                q[i].status = .queued; q[i].leaseUntil = nil; q[i].leaseOwner = nil
            }
        }
    }

    private func collect() async {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        var url: URL?
        var text: String?
        var images: [String] = []
        for p in providers {
            if url == nil, p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               let u = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL, u.scheme?.hasPrefix("http") == true {
                url = u
            } else if p.hasItemConformingToTypeIdentifier(UTType.image.identifier), images.count < 4 {
                if let d = await Self.scaledImage(p, max: 2000) {
                    let name = UUID().uuidString + ".jpg"
                    try? d.write(to: Container.inboxImages.appendingPathComponent(name), options: .atomic)
                    images.append(name)
                }
            } else if text == nil, p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                      let t = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                text = t
            }
        }
        if url == nil, let t = text, let u = HTML.firstURL(in: t, includeSocial: true) { url = u }

        let item: PendingImport
        if let u = url { item = PendingImport(kind: .url, url: u.absoluteString, text: text) }
        else if !images.isEmpty { item = PendingImport(kind: .images, text: text, imageFiles: images) }
        else if let t = text, !t.isEmpty { item = PendingImport(kind: .text, text: t) }
        else { await MainActor.run { model.state = .failed(String(localized: "לא נמצא קישור, טקסט או תמונה לשמירה.")) }; return }

        var queued = item
        queued.status = .working
        queued.leaseUntil = Date().addingTimeInterval(Self.leaseSeconds)
        queued.leaseOwner = "ext"
        Container.enqueue(queued)
        await MainActor.run { model.itemID = item.id; model.state = .saved }

        guard SharedSettings.aiConsent, Secrets.claudeKey?.isEmpty == false else {
            Self.release(item.id)
            await MainActor.run { model.state = .savedOnly }
            return
        }
        await MainActor.run { model.state = .working(String(localized: "קורא את הפוסט…")) }
        do {
            let id = item.id
            let r = try await Importer.run(queued) { stage, _ in
                Task { @MainActor in self.model.state = .working(stage) }
                Container.updateQueue { q in if let i = q.firstIndex(where: { $0.id == id }) { q[i].stage = stage } }
            }
            // Deliver only if the lease is still ours (the app may have taken the item over after a timeout).
            var mine = false
            Container.updateQueue { q in
                if let i = q.firstIndex(where: { $0.id == id }) { mine = Container.holdsLease(q[i], owner: "ext") }
            }
            guard mine, !Task.isCancelled else {
                Self.release(id)
                await MainActor.run { model.state = .savedOnly }
                return
            }
            Container.deliver(r)
            Container.updateQueue { q in q.removeAll { $0.id == id } }
            await MainActor.run { model.state = .done(r.title) }
        } catch {
            // Leave it queued so the app retries it with a fresh lease.
            Self.release(item.id)
            await MainActor.run { model.state = .savedOnly }
        }
    }

    /// Loads an image as a file (no full-size Data in memory) and downscales it with ImageIO.
    private static func scaledImage(_ p: NSItemProvider, max: CGFloat) async -> Data? {
        let viaFile: Data? = await withCheckedContinuation { c in
            p.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, _ in
                // The file is only valid inside this callback.
                c.resume(returning: url.flatMap { Importer.downscale(fileAt: $0, max: max) })
            }
        }
        if let viaFile { return viaFile }
        guard let d = await imageData(p) else { return nil }
        return Importer.downscale(d, max: max)
    }

    private static func imageData(_ p: NSItemProvider) async -> Data? {
        await withCheckedContinuation { c in
            p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { d, _ in c.resume(returning: d) }
        }
    }
}

@MainActor
final class ShareModel: ObservableObject {
    enum State: Equatable { case collecting, saved, savedOnly, working(String), done(String), failed(String) }
    @Published var state: State = .collecting
    var itemID: String?
}

struct ShareCard: View {
    @ObservedObject var model: ShareModel
    var close: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 16) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [Color(red: 0.94, green: 0.2, blue: 0.34), Color(red: 0.82, green: 0.33, blue: 0.85)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 64, height: 64)
                    icon.font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                }
                Text(title).font(.system(size: 20, weight: .semibold)).multilineTextAlignment(.center)
                Text(subtitle).font(.system(size: 15)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(3)
                if case .working = model.state { ProgressView().padding(.top, 2) }
                Button(action: close) {
                    Text(closeTitle).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Capsule().fill(Color(red: 0.12, green: 0.12, blue: 0.12)))
                }
                .padding(.top, 4)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 28).fill(Color(.systemBackground)))
            .padding(12)
        }
        .animation(.spring(duration: 0.35), value: model.state)
        .onChange(of: model.state) { _, s in
            if case .done = s { DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { close() } }
        }
    }

    @ViewBuilder private var icon: some View {
        switch model.state {
        case .failed: Image(systemName: "exclamationmark")
        case .working, .collecting: Image(systemName: "sparkles")
        default: Image(systemName: "checkmark")
        }
    }
    private var title: String {
        switch model.state {
        case .collecting: String(localized: "שומר…")
        case .saved, .savedOnly: String(localized: "נשמר ✓")
        case .working: String(localized: "מסדר את המתכון")
        case .done(let t): t
        case .failed: String(localized: "לא נשמר")
        }
    }
    private var subtitle: String {
        switch model.state {
        case .collecting, .saved: String(localized: "רק רגע")
        case .savedOnly: String(localized: "המתכון יסודר כשתפתחו את האפליקציה.")
        case .working(let s): s
        case .done: String(localized: "המתכון מוכן באפליקציה.")
        case .failed(let m): m
        }
    }
    private var closeTitle: String {
        if case .working = model.state { return String(localized: "המשך ברקע") }
        return String(localized: "סגירה")
    }
}
