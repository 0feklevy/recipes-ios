import SwiftUI
import UIKit

// Design tokens measured from Osta (see notes): capsule controls, 14-16pt radii, almost no shadows.
extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
    static let brand = Color(hex: 0xEE3051)
    static let brandDeep = Color(hex: 0xBE2746)
    static let ink = Color(hex: 0x111111)
    static let ink2 = Color(hex: 0x5C5C5C)
    static let ink3 = Color(hex: 0x9A9AA0)
    static let tint = Color(hex: 0xF6F4FC)
    static let fill = Color(hex: 0xEBEBEB)
    static let field = Color(hex: 0xF2F2F3)
    static let dark = Color(hex: 0x1F1F1F)
    static let hairline = Color(hex: 0xEDEDED)
    static let stroke = Color(hex: 0xE6E6E6)
    static let pinkChip = Color(hex: 0xFCD9E3)
    static let good = Color(hex: 0x1E9E5A)
    static let warn = Color(hex: 0xE08A00)
}

extension LinearGradient {
    static let brand = LinearGradient(colors: [Color(hex: 0xEF3357), Color(hex: 0xD254D8)], startPoint: .leading, endPoint: .trailing)
}
extension AngularGradient {
    static let ring = AngularGradient(colors: [Color(hex: 0xF23255), Color(hex: 0xEB3D8A), Color(hex: 0xD154DC), Color(hex: 0x7B6CF6), Color(hex: 0xF23255)], center: .center)
}

extension Font {
    static func app(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
}

// MARK: - App mark / FAB

struct AppMark: View {
    var size: CGFloat = 60
    var spinning = false
    var bookmark = true
    @State private var angle = 0.0
    var body: some View {
        ZStack {
            Circle().fill(AngularGradient.ring).rotationEffect(.degrees(angle))
            Circle().fill(Color(hex: 0xF7F3F4)).padding(size * 0.085)
                .overlay(Circle().stroke(Color.black.opacity(0.06), lineWidth: 1).padding(size * 0.085))
            Circle().fill(.white).padding(size * 0.22)
                .shadow(color: .black.opacity(0.10), radius: size * 0.05, y: size * 0.02)
            if bookmark { BookmarkShape().fill(LinearGradient.brand).frame(width: size * 0.2, height: size * 0.26) }
        }
        .frame(width: size, height: size)
        .onAppear { if spinning { withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { angle = 360 } } }
    }
}

/// The bookmark ribbon from the app icon.
struct BookmarkShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let rad = r.width * 0.15, notch = r.height * 0.25
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + rad))
        p.addQuadCurve(to: CGPoint(x: r.minX + rad, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - rad, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + rad), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY - notch))
        p.closeSubpath()
        return p
    }
}

struct FAB: View {
    var isOpen = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            ZStack {
                AppMark(size: 60, bookmark: false)
                Image(systemName: "plus").font(.system(size: 20, weight: .medium)).foregroundStyle(Color.ink)
                    .rotationEffect(.degrees(isOpen ? 45 : 0))
            }
            .shadow(color: Color(hex: 0xD154DC).opacity(0.25), radius: 10, y: 4)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(isOpen ? Text("סגירה") : Text("הוספת מתכון"))
    }
}

struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

// MARK: - Buttons

struct CircleIcon: View {
    var system: String
    var size: CGFloat = 36
    var body: some View {
        Image(systemName: system).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(Color.ink)
            .frame(width: size, height: size).background(Circle().fill(.white))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
}

enum CapsuleKind { case dark, brand, gradient, outline, tint }

struct CapsuleLabel: View {
    var title: String
    var icon: String? = nil
    var kind: CapsuleKind = .dark
    var height: CGFloat = 52
    var full = true
    var body: some View {
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon).font(.system(size: 15, weight: .semibold)) }
            Text(LocalizedStringKey(title)).font(.app(height >= 50 ? 17 : 15, .semibold))
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: full ? .infinity : nil, minHeight: height)
        .foregroundStyle(foreground)
        .background(background)
        .overlay(overlay)
        .contentShape(Capsule())
    }
    @ViewBuilder private var background: some View {
        switch kind {
        case .dark: Capsule().fill(Color.dark)
        case .brand: Capsule().fill(Color.brand)
        case .gradient: Capsule().fill(LinearGradient.brand)
        case .outline: Capsule().fill(.white)
        case .tint: Capsule().fill(Color.tint)
        }
    }
    @ViewBuilder private var overlay: some View {
        if kind == .outline { Capsule().stroke(Color(hex: 0xE2E2E2), lineWidth: 1) }
    }
    private var foreground: Color { kind == .outline || kind == .tint ? .ink : .white }
}

/// Outline capsule with gradient stroke and gradient text (Osta's "Share" pill).
struct GradientPill: View {
    var title: String
    var icon: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
            Text(LocalizedStringKey(title)).font(.app(15, .semibold))
        }
        .foregroundStyle(LinearGradient.brand)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Capsule().fill(.white))
        .overlay(Capsule().strokeBorder(LinearGradient.brand, lineWidth: 1.5))
    }
}

struct Chip: View {
    var title: String
    var selected = false
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
            Text(LocalizedStringKey(title)).font(.app(14, selected ? .semibold : .medium)).lineLimit(1)
        }
        .padding(.horizontal, 14).frame(height: 34)
        .foregroundStyle(selected ? Color.brand : Color.ink)
        .background(Capsule().fill(selected ? Color.pinkChip : Color.field))
    }
}

struct SectionHeader: View {
    var title: String
    var chevron = true
    var body: some View {
        HStack(spacing: 4) {
            Text(LocalizedStringKey(title)).font(.app(20, .semibold)).foregroundStyle(Color.ink)
            if chevron { Image(systemName: "chevron.forward").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.ink) }
            Spacer()
        }
    }
}

// MARK: - Images

final class ImageCache {
    static let shared = NSCache<NSString, UIImage>()
    static func image(_ url: URL, maxPixel: CGFloat = 900) -> UIImage? {
        let key = "\(url.path)#\(Int(maxPixel))" as NSString
        if let i = shared.object(forKey: key) { return i }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        shared.setObject(img, forKey: key)
        return img
    }
}

struct StoredImage: View {
    var name: String?
    var maxPixel: CGFloat = 900
    var placeholderIcon = "fork.knife"
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(hex: 0xFBE7EC), Color(hex: 0xF1E6FA)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: placeholderIcon).font(.system(size: 26, weight: .light)).foregroundStyle(Color.brand.opacity(0.5))
                }
            }
        }
        .task(id: name) {
            guard let u = Container.imageURL(name) else { image = nil; return }
            let mp = maxPixel
            image = await Task.detached(priority: .userInitiated) { ImageCache.image(u, maxPixel: mp) }.value
        }
    }
}

struct IngredientThumb: View {
    var item: CatalogItem?
    var size: CGFloat = 44
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28).fill(.white)
            if let u = item?.imageURL, let img = ImageCache.image(u, maxPixel: size * 3) {
                Image(uiImage: img).resizable().scaledToFit().padding(size * 0.04)
            } else {
                Image(systemName: "leaf").font(.system(size: size * 0.38, weight: .light)).foregroundStyle(Color.ink3)
            }
        }
        .frame(width: size, height: size)
        .overlay(RoundedRectangle(cornerRadius: size * 0.28).stroke(Color.hairline, lineWidth: 1))
    }
}

struct Avatar: View {
    var name: String?
    var size: CGFloat = 28
    var body: some View {
        StoredImage(name: name, maxPixel: size * 3, placeholderIcon: "person.fill")
            .frame(width: size, height: size).clipShape(Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
    }
}

// MARK: - Toast

struct ToastView: View {
    var text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.good)
            Text(text).font(.app(15, .medium)).foregroundStyle(.white).lineLimit(2)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(Capsule().fill(Color.dark))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
}

// MARK: - Helpers

/// Numbers, units and Latin handles stay left-to-right inside Hebrew text.
func ltr(_ s: String) -> String { "\u{2066}\(s)\u{2069}" }
/// Quantity ("⅔ כוס", "2 cups"): first-strong isolate, so Hebrew units read right-to-left after the number.
func qtyIso(_ s: String) -> String { "\u{2068}\(s)\u{2069}" }

func minutesText(_ m: Int) -> String {
    if m < 60 { return String(localized: "\(m) דק׳") }
    let h = m / 60, r = m % 60
    return r == 0 ? String(localized: "\(h) שע׳") : String(localized: "\(h) שע׳ \(r) דק׳")
}

extension View {
    func card(radius: CGFloat = 16) -> some View {
        self.background(RoundedRectangle(cornerRadius: radius).fill(.white))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color(hex: 0xEEEEEE), lineWidth: 1))
    }
}

enum Haptic {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
