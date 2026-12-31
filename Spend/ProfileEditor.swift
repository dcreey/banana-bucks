import SwiftUI
import SwiftData
import PhotosUI

/// Round profile picture, or the name's initial on a teal disc when there is no photo.
struct ProfileAvatar: View {
    let profile: Profile?
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let data = profile?.photo, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Theme.teal
                    Text(String((profile?.name ?? "?").prefix(1)).uppercased())
                        .font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// Small yellow capsule with dark green type for toolbar buttons (Cancel).
struct YellowToolbarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.deepGreen)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Theme.yellow))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Top-left yellow Cancel button. On iOS 26 the system wraps toolbar buttons in a glass circle that clipped the label to
/// its first letter, so the wrapper is hidden and the label sized to fit.
struct CancelToolbarItem: ToolbarContent {
    let action: () -> Void
    private var button: some View {
        Button("Cancel", action: action).buttonStyle(YellowToolbarButtonStyle()).fixedSize()
    }
    @ToolbarContentBuilder var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .cancellationAction) { button }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .cancellationAction) { button }
        }
    }
}

/// Create a profile (`profile == nil`) or edit one: a small picture and a name.
struct ProfileEditor: View {
    let profile: Profile?
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @AppStorage("activeProfile") private var activeID = ""
    @AppStorage("language") private var language = AppLanguage.es.rawValue
    @State private var name = ""
    @State private var photo: Data?
    @State private var pick: PhotosPickerItem?

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                PhotosPicker(selection: $pick, matching: .images) {
                    ZStack(alignment: .bottomTrailing) {
                        ProfileAvatar(profile: preview, size: 96)
                        Image(systemName: "camera.fill").font(.caption)
                            .padding(7).background(Circle().fill(Theme.yellow)).foregroundStyle(Theme.deepGreen)
                    }
                }
                if photo != nil {
                    Button("Remove photo", role: .destructive) { photo = nil; pick = nil }.font(.subheadline)
                }
                TextField("Name", text: $name)
                    .padding(14).background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                Spacer()
            }
            .padding(16)
            .background(AppBackground())
            .navigationTitle(profile == nil ? "New profile" : "Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { CancelToolbarItem { dismiss() } }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) { Text("Save").frame(maxWidth: .infinity) }
                    .buttonStyle(YellowButtonStyle())
                    .disabled(trimmed.isEmpty)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.bar)
            }
            .onAppear { name = profile?.name ?? ""; photo = profile?.photo }
            .onChange(of: pick) { _, item in
                guard let item else { return }
                Task { if let data = try? await item.loadTransferable(type: Data.self) { photo = Self.thumbnail(data) } }
            }
        }
    }

    /// A throwaway profile so the avatar can show the unsaved name and photo.
    private var preview: Profile { let p = Profile(name: trimmed.isEmpty ? "?" : trimmed); p.photo = photo; return p }

    private func save() {
        if let profile {
            profile.name = trimmed
            profile.photo = photo
        } else {
            let p = Profile(name: trimmed)
            p.photo = photo
            ctx.insert(p)
            activeID = p.id.uuidString
        }
        dismiss()
    }

    /// Square-cropped 256 px JPEG, so photos stay small in the store.
    static func thumbnail(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let side = min(image.size.width, image.size.height)
        guard side > 0 else { return nil }
        let target = CGSize(width: 256, height: 256)
        let scale = target.width / side
        let renderer = UIGraphicsImageRenderer(size: target)
        let out = renderer.image { _ in
            image.draw(in: CGRect(x: (target.width - image.size.width * scale) / 2, y: (target.height - image.size.height * scale) / 2,
                                  width: image.size.width * scale, height: image.size.height * scale))
        }
        return out.jpegData(compressionQuality: 0.8)
    }
}
