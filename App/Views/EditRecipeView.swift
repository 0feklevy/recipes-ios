import SwiftUI
import PhotosUI

/// Full-screen manual editor, used for "Manual" in the add sheet and "Edit" on a recipe.
struct EditRecipeView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let original: Recipe?
    var onSave: (() -> Void)? = nil

    @State private var title = ""
    @State private var category = "עיקריות"
    @State private var minutes = ""
    @State private var servings = ""
    @State private var ingredients = ""
    @State private var steps = ""
    @State private var notes = ""
    @State private var tags = ""
    @State private var link = ""
    @State private var image: String?
    @State private var newImage: UIImage?       // preview, built from the already downscaled data
    @State private var newImageData: Data?
    @State private var pick: PhotosPickerItem?
    @State private var confirmDiscard = false

    private let cats = ["מרקים", "עיקריות", "סלטים", "תוספות", "מאפים וקינוחים", "ארוחות בוקר", "משקאות", "אחר"]

    init(recipe: Recipe?, onSave: (() -> Void)? = nil) {
        original = recipe
        self.onSave = onSave
        if let r = recipe {
            _title = State(initialValue: r.title)
            _category = State(initialValue: r.category)
            _minutes = State(initialValue: r.timeMinutes.map(String.init) ?? "")
            _servings = State(initialValue: r.servings ?? "")
            _ingredients = State(initialValue: r.ingredients.joined(separator: "\n"))
            _steps = State(initialValue: r.steps.joined(separator: "\n\n"))
            _notes = State(initialValue: r.notes ?? "")
            _tags = State(initialValue: r.tags.joined(separator: ", "))
            _link = State(initialValue: r.permalink ?? r.externalURL ?? "")
            _image = State(initialValue: r.image)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    PhotosPicker(selection: $pick, matching: .images) { cover }
                        .onChange(of: pick) { _, it in
                            Task {
                                guard let d = try? await it?.loadTransferable(type: Data.self) else { return }
                                // Downscale off the main thread; the full-size bitmap is never decoded.
                                let small = await Task.detached(priority: .userInitiated) { Importer.downscale(d, max: 1200) }.value
                                newImageData = small
                                newImage = UIImage(data: small)
                            }
                        }

                    field("שם המתכון") {
                        TextField("למשל: שקשוקה של שבת", text: $title, axis: .vertical).font(.app(20, .semibold))
                    }
                    field("קטגוריה") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) { ForEach(cats, id: \.self) { c in Button { category = c } label: { Chip(title: c, selected: category == c) } } }
                        }
                    }
                    HStack(spacing: 12) {
                        field("זמן (דקות)") { TextField("30", text: $minutes).keyboardType(.numberPad).box() }
                        field("מנות") { TextField("4 מנות", text: $servings).box() }
                    }
                    field("מרכיבים", hint: "שורה לכל מרכיב. אפשר לקבץ: \"לרוטב: 2 כפות סויה\"") {
                        TextEditor(text: $ingredients).frame(minHeight: 180).editor()
                    }
                    field("אופן ההכנה", hint: "שורה ריקה בין שלב לשלב") {
                        TextEditor(text: $steps).frame(minHeight: 220).editor()
                    }
                    field("הערות") { TextEditor(text: $notes).frame(minHeight: 90).editor() }
                    field("תגיות", hint: "מופרדות בפסיק") { TextField("טבעוני, מהיר", text: $tags).box() }
                    field("קישור למקור") {
                        TextField("https://", text: $link).keyboardType(.URL).textInputAutocapitalization(.never)
                            .environment(\.layoutDirection, .leftToRight).box()
                    }
                }
                .padding(20).padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.white)
            .navigationTitle(original == nil ? Text("מתכון חדש") : Text("עריכת מתכון")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("ביטול") { if dirty { confirmDiscard = true } else { dismiss() } }.tint(Color.ink)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("שמירה") { save() }.font(.app(17, .semibold)).tint(Color.brand)
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("לבטל את השינויים?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("ביטול השינויים", role: .destructive) { dismiss() }
                Button("המשך עריכה", role: .cancel) {}
            }
        }
    }

    private var cover: some View {
        ZStack {
            if let i = newImage { Image(uiImage: i).resizable().scaledToFill() }
            else if image != nil { StoredImage(name: image, maxPixel: 900) }
            else {
                RoundedRectangle(cornerRadius: 20).fill(Color.tint)
                VStack(spacing: 8) {
                    Image(systemName: "camera").font(.system(size: 26, weight: .medium))
                    Text("הוספת תמונה").font(.app(15, .medium))
                }
                .foregroundStyle(Color.ink2)
            }
        }
        .frame(height: 200).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(alignment: .bottomLeading) {
            if newImage != nil || image != nil {
                Image(systemName: "pencil").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.ink)
                    .frame(width: 34, height: 34).background(Circle().fill(.white)).padding(10)
            }
        }
    }

    private func field<C: View>(_ label: String, hint: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedStringKey(label)).font(.app(14, .semibold)).foregroundStyle(Color.ink2)
            content()
            if let hint { Text(LocalizedStringKey(hint)).font(.app(12)).foregroundStyle(Color.ink3) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dirty: Bool {
        guard let o = original else { return !title.isEmpty || !ingredients.isEmpty || !steps.isEmpty }
        return o.title != title || o.ingredients.joined(separator: "\n") != ingredients || o.steps.joined(separator: "\n\n") != steps || newImage != nil
    }

    private func save() {
        var r = original ?? Recipe(title: title, origin: "manual")
        r.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        r.category = category
        r.timeMinutes = Int(minutes.filter(\.isNumber))
        r.servings = servings.isEmpty ? nil : servings
        r.ingredients = ingredients.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let blocks = steps.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        r.steps = blocks.count > 1 ? blocks : steps.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        r.notes = notes.isEmpty ? nil : notes
        r.tags = tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let l = link.trimmingCharacters(in: .whitespaces)
        if !l.isEmpty { if r.origin == "manual" { r.externalURL = l } else if r.permalink == nil { r.externalURL = l } }
        if let d = newImageData {
            r.image = Container.saveMedia(d, name: "\(r.id)-\(Int(Date().timeIntervalSince1970)).jpg")
        }
        r.completeness = r.ingredients.isEmpty || r.steps.isEmpty ? "partial" : "full"
        r.isRecipe = true
        if original == nil { store.add(r) } else { store.update(r) }
        Haptic.success()
        store.showToast(original == nil ? "המתכון נשמר" : "השינויים נשמרו")
        dismiss()
        onSave?()
    }
}

private extension View {
    func box() -> some View {
        padding(.horizontal, 14).frame(minHeight: 48).background(RoundedRectangle(cornerRadius: 14).fill(Color.field))
    }
    func editor() -> some View {
        font(.app(16)).scrollContentBackground(.hidden).padding(10).background(RoundedRectangle(cornerRadius: 14).fill(Color.field))
    }
}
