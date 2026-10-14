import SwiftUI

/// Dark green / teal palette taken from the banana-leaf background painting.
enum Theme {
    static let deepGreen = Color(red: 0.055, green: 0.231, blue: 0.200)   // #0E3B33
    static let teal = Color(red: 0.122, green: 0.541, blue: 0.518)        // #1F8A84
    static let accent = Color(red: 0.361, green: 0.784, blue: 0.741)      // #5CC8BD
    /// Panel behind every block of text so it stays readable over the painting.
    static let yellow = Color(red: 0.969, green: 0.816, blue: 0.220)       // #F7D038, banana
    static let card = deepGreen.opacity(0.86)
    static let cardSelected = teal
}

struct AppBackground: View {
    var body: some View {
        ZStack {
            Theme.deepGreen
            Image("Background").resizable().scaledToFill()
        }
        .ignoresSafeArea()
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Banana-yellow capsule with dark green type, used for every button that isn't a plain toolbar/destructive action.
struct YellowButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.deepGreen)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(Capsule().fill(Theme.yellow))
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.8 : 1)
    }
}

struct AddExpenseButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) { Label("Add expense", systemImage: "plus") }
            .buttonStyle(YellowButtonStyle())
            .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
            .padding(16)
    }
}
