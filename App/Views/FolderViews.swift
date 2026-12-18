import SwiftUI

struct FolderDetailView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let folderID: String
    @State private var showAdd = false
    @State private var rename = false
    @State private var newName = ""
    @State private var confirmDelete = false

    var body: some View {
        let f = store.lib.folders.first { $0.id == folderID }
        let rs = f.map(store.folderRecipes) ?? []
        ScrollView {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    Collage(images: rs.prefix(4).map(\.image))
                        .frame(width: 240, height: 240).clipShape(RoundedRectangle(cornerRadius: 18))
                        .padding(.top, 56)
                    HStack {
                        Button { dismiss() } label: { CircleIcon(system: "chevron.backward") }
                        Spacer()
                        Menu {
                            Button { showAdd = true } label: { Label("הוספת מתכונים", systemImage: "plus") }
                            Button { newName = f?.name ?? ""; rename = true } label: { Label("שינוי שם", systemImage: "pencil") }
                            ShareLink(item: rs.map { RecipeText.share($0) }.joined(separator: "\n\n———\n\n")) { Label("שיתוף", systemImage: "square.and.arrow.up") }
                            Divider()
                            Button(role: .destructive) { confirmDelete = true } label: { Label("מחיקת התיקייה", systemImage: "trash") }
                        } label: { CircleIcon(system: "ellipsis") }
                    }
                    .padding(.horizontal, 16)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(f?.name ?? "").font(.app(28, .semibold))
                    Text("\(rs.count) מתכונים").font(.app(15)).foregroundStyle(Color.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20).background(RoundedRectangle(cornerRadius: 20).fill(.white))
                .shadow(color: .black.opacity(0.08), radius: 18, y: 6)
                .padding(.horizontal, 16).padding(.top, -28)

                VStack(spacing: 0) {
                    Button { showAdd = true } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "plus").font(.system(size: 22, weight: .light)).foregroundStyle(Color.ink)
                                .frame(width: 72, height: 72).background(RoundedRectangle(cornerRadius: 10).fill(Color.fill))
                            Text("הוספה לתיקייה").font(.app(15, .semibold)).foregroundStyle(Color.ink)
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                    ForEach(rs) { r in
                        NavigationLink(value: r.id) {
                            HStack(spacing: 14) {
                                StoredImage(name: r.image, maxPixel: 240).frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(r.title).font(.app(15, .semibold)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                                    Text(r.author ?? "").font(.app(13)).foregroundStyle(Color.ink2)
                                }
                                Spacer()
                                Avatar(name: r.avatar, size: 26)
                                Menu {
                                    Button(role: .destructive) { store.toggle(r.id, in: folderID) } label: { Label("הסרה מהתיקייה", systemImage: "folder.badge.minus") }
                                } label: { Image(systemName: "ellipsis").foregroundStyle(Color.ink2).frame(width: 30, height: 30) }
                            }
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 18)
            }
            .padding(.bottom, 60)
        }
        .background(Color.white)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showAdd) { AddRecipesToFolderSheet(folderID: folderID).presentationDetents([.large]).presentationCornerRadius(24) }
        .alert("שינוי שם", isPresented: $rename) {
            TextField("שם", text: $newName)
            Button("שמירה") { if let i = store.lib.folders.firstIndex(where: { $0.id == folderID }), !newName.isEmpty { store.lib.folders[i].name = newName; store.save() } }
            Button("ביטול", role: .cancel) {}
        }
        .alert("למחוק את התיקייה?", isPresented: $confirmDelete) {
            Button("כן, למחוק", role: .destructive) { store.lib.folders.removeAll { $0.id == folderID }; store.save(); dismiss() }
            Button("ביטול", role: .cancel) {}
        } message: { Text("המתכונים עצמם יישארו.") }
    }
}

struct SaveToFolderSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let recipeID: String
    @State private var showNew = false
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 18) {
                    ForEach(store.lib.folders) { f in
                        let on = f.recipeIDs.contains(recipeID)
                        Button { store.toggle(recipeID, in: f.id); Haptic.tap() } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Collage(images: store.folderRecipes(f).prefix(4).map(\.image)).aspectRatio(1, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? Color.brand : .clear, lineWidth: 2.5))
                                    .overlay(alignment: .topTrailing) {
                                        if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(.white, Color.brand).padding(8) }
                                    }
                                Text(f.name).font(.app(14, .semibold)).foregroundStyle(Color.ink).lineLimit(1)
                                Text("\(f.recipeIDs.count) מתכונים").font(.app(12)).foregroundStyle(Color.ink2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button("תיקייה חדשה") { showNew = true }.font(.app(16, .semibold)).foregroundStyle(Color.ink)
                    Spacer()
                    Button { dismiss() } label: { CapsuleLabel(title: "שמירה", kind: .dark, height: 46, full: false) }
                }
                .padding(.horizontal, 20).padding(.vertical, 10).background(.white)
            }
            .navigationTitle("שמירה לתיקייה").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showNew) { NewFolderSheet(addRecipeID: recipeID).presentationDetents([.height(260)]) }
        }
    }
}

struct NewFolderSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var addRecipeID: String? = nil
    @State private var name = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("תיקייה חדשה").font(.app(20, .semibold)).padding(.top, 24)
            HStack {
                TextField("למשל: ארוחות ערב מהירות", text: $name).font(.app(17)).focused($focused)
                    .onChange(of: name) { _, v in if v.count > 50 { name = String(v.prefix(50)) } }
                Text("\(name.count)/50").font(.app(12)).foregroundStyle(Color.ink3)
            }
            .padding(.horizontal, 16).frame(height: 50).background(RoundedRectangle(cornerRadius: 12).fill(Color.field))
            Button {
                _ = store.createFolder(name.trimmingCharacters(in: .whitespaces), with: addRecipeID.map { [$0] } ?? [])
                Haptic.success(); dismiss()
            } label: { CapsuleLabel(title: "יצירה", kind: .dark) }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty).opacity(name.isEmpty ? 0.4 : 1)
        }
        .padding(.horizontal, 20)
        .onAppear { focused = true }
    }
}

struct AddRecipesToFolderSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let folderID: String
    @State private var q = ""
    var body: some View {
        let f = store.lib.folders.first { $0.id == folderID }
        let rs = store.recipes.filter { $0.isRecipe && (q.isEmpty || Search.text($0).contains(Search.norm(q))) }
        NavigationStack {
            List(rs) { r in
                let on = f?.recipeIDs.contains(r.id) == true
                Button { store.toggle(r.id, in: folderID) } label: {
                    HStack(spacing: 12) {
                        StoredImage(name: r.image, maxPixel: 150).frame(width: 44, height: 44).clipShape(Circle())
                        Text(r.title).font(.app(15)).foregroundStyle(Color.ink).lineLimit(2)
                        Spacer()
                        Image(systemName: on ? "checkmark.circle.fill" : "plus.circle").font(.system(size: 22)).foregroundStyle(on ? Color.brand : Color.ink3)
                    }
                }
            }
            .listStyle(.plain)
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "חיפוש מתכון")
            .navigationTitle(f.map { Text("הוספה ל\($0.name)") } ?? Text("הוספה לתיקייה")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("סיום") { dismiss() }.bold().tint(.ink) } }
        }
    }
}
