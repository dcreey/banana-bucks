import SwiftUI
import SwiftData

/// Toolbar menu to switch profiles (or add one). Each profile has its own expenses and trips.
struct ProfileMenu: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @AppStorage("activeProfile") private var activeID = ""
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @State private var showNew = false

    var body: some View {
        let current = profiles.active(activeID)
        Menu {
            ForEach(profiles) { p in
                Button { activeID = p.id.uuidString } label: {
                    if p.id == current?.id { Label(p.name, systemImage: "checkmark") } else { Text(p.name) }
                }
            }
            Divider()
            Button("New profile…", systemImage: "plus") { showNew = true }
        } label: {
            HStack(spacing: 6) {
                ProfileAvatar(profile: current, size: 24)
                Text(current?.name ?? tr("Profile")).lineLimit(1)
            }
            .frame(maxWidth: 170)
        }
        .sheet(isPresented: $showNew) { ProfileEditor(profile: nil) }
    }
}
