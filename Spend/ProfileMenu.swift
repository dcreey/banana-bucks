import SwiftUI
import SwiftData

/// Toolbar menu to switch profiles (or add one). Each profile has its own expenses and trips.
struct ProfileMenu: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @State private var showNew = false
    @State private var newName = ""

    var body: some View {
        let current = profiles.active(activeID)
        Menu {
            ForEach(profiles) { p in
                Button { activeID = p.id.uuidString } label: {
                    if p.id == current?.id { Label(p.name, systemImage: "checkmark") } else { Text(p.name) }
                }
            }
            Divider()
            Button("New profile…", systemImage: "plus") { newName = ""; showNew = true }
        } label: {
            Label(current?.name ?? tr("Profile"), systemImage: "person.crop.circle")
                .lineLimit(1).frame(maxWidth: 150)
        }
        .alert("New profile", isPresented: $showNew) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                let p = Profile(name: name)
                ctx.insert(p)
                activeID = p.id.uuidString
            }
        }
    }
}
