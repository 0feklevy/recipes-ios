import SwiftUI

/// First launch: what the app does, how to share from Instagram, consent for AI extraction, optional backup import.
struct OnboardingView: View {
    @Environment(Store.self) private var store
    @State private var page = 0
    @State private var consent = SharedSettings.aiConsent
    @State private var importing = false

    private let food = ["salmon", "lemon", "garlic", "tomato", "avocado", "egg", "basil", "chili-pepper", "pasta"]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                welcome.tag(0)
                share.tag(1)
                ai.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.easeInOut, value: page)

            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule().fill(i == page ? Color.ink : Color(hex: 0xD9D9DE)).frame(width: i == page ? 18 : 6, height: 6)
                }
            }
            .padding(.bottom, 18)

            VStack(spacing: 10) {
                Button {
                    if page < 2 { page += 1 } else { finish() }
                } label: { CapsuleLabel(title: page < 2 ? "המשך" : "בואו נתחיל", kind: .dark) }
                if page == 2 {
                    Button { importing = true } label: {
                        Text("יש לי קובץ גיבוי").font(.app(15, .medium)).foregroundStyle(Color.ink2).frame(height: 40)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 12)
        }
        .background(Color.white)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { res in
            guard case .success(let u) = res else { return }
            let ok = u.startAccessingSecurityScopedResource()
            defer { if ok { u.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: u), let l = try? Backup.read(d) {
                let n = Backup.restore(l, into: &store.lib)
                let m = Backup.lastMedia
                store.showToast(m.error == nil ? "נוספו \(n) מתכונים" : "נוספו \(n) מתכונים · נשמרו \(m.saved) מתוך \(m.total) תמונות: \(m.error ?? "")")
                finish()
            } else { store.showToast("הקובץ לא נקרא") }
        }
    }

    private var welcome: some View {
        VStack(spacing: 22) {
            Spacer()
            ZStack {
                ForEach(Array(food.enumerated()), id: \.offset) { i, id in
                    let a = Double(i) / Double(food.count) * 2 * .pi
                    IngredientImage(id: id).frame(width: 74, height: 74).clipShape(Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 3)).shadow(color: .black.opacity(0.08), radius: 8, y: 3)
                        .offset(x: cos(a) * 118, y: sin(a) * 118)
                }
                AppMark(size: 92)
            }
            .frame(height: 320)
            Text("כל המתכונים שלך,\nבמקום אחד").font(.app(32, .semibold)).multilineTextAlignment(.center)
            Text("שומרים מאינסטגרם, טיקטוק ואתרים, והאפליקציה מסדרת לבד: מרכיבים, שלבים, ערכים תזונתיים ורשימת קניות.")
                .font(.app(16)).foregroundStyle(Color.ink2).multilineTextAlignment(.center).padding(.horizontal, 32)
            Spacer()
        }
    }

    private var share: some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer()
            Text("שמירה בשתי לחיצות").font(.app(30, .semibold))
            ForEach(Array([("paperplane", "בפוסט לוחצים על שיתוף"), ("square.and.arrow.up", "בוחרים \"המתכונים שלי\""), ("sparkles", "המתכון מסודר ומחכה לכם")].enumerated()), id: \.offset) { i, s in
                HStack(spacing: 16) {
                    Image(systemName: s.0).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 52, height: 52).background(RoundedRectangle(cornerRadius: 16).fill(LinearGradient.brand))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("שלב \(i + 1)").font(.app(13, .medium)).foregroundStyle(Color.ink3)
                        Text(LocalizedStringKey(s.1)).font(.app(18, .semibold))
                    }
                }
            }
            Text("אפשר גם להדביק קישור, לצלם דף מספר, לייבא צילום מסך או להקליד ידנית.").font(.app(15)).foregroundStyle(Color.ink2)
            Spacer()
        }
        .padding(.horizontal, 28)
    }

    private var ai: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Image(systemName: "wand.and.stars").font(.system(size: 34, weight: .semibold)).foregroundStyle(LinearGradient.brand)
            Text("חילוץ חכם עם Claude").font(.app(30, .semibold))
            Text("כדי להפוך פוסט או תמונה למתכון מסודר, האפליקציה שולחת את הטקסט, הקישור או התמונה ששיתפתם ל-Claude של Anthropic, דרך מפתח ה-API שלכם. שום מידע אחר לא נשלח, ואין לנו שרתים או חשבונות משתמש.")
                .font(.app(15)).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: $consent) {
                Text("אני מאשר/ת לשלוח תוכן שאני משתף/ת ל-Anthropic לצורך חילוץ המתכון").font(.app(15, .medium))
            }
            .tint(Color.brand)
            .padding(16).background(RoundedRectangle(cornerRadius: 16).fill(Color.tint))
            Text("אפשר לשנות בכל רגע בהגדרות. בלי אישור, עדיין אפשר להוסיף מתכונים ידנית.").font(.app(13)).foregroundStyle(Color.ink3)
            Spacer()
        }
        .padding(.horizontal, 28)
    }

    private func finish() {
        SharedSettings.aiConsent = consent
        store.lib.seenOnboarding = true
        store.saveNow()
    }
}

/// Bundled ingredient photo by catalog id.
struct IngredientImage: View {
    var id: String
    var body: some View {
        if let u = AppBundle.resource("IngredientImages/\(id).jpg"), let i = ImageCache.image(u, maxPixel: 256) {
            Image(uiImage: i).resizable().scaledToFill()
        } else {
            Circle().fill(Color.field)
        }
    }
}
