import SwiftUI

/// Dark green / teal palette taken from the banana-leaf background painting.
enum Theme {
    static let deepGreen = Color(red: 0.055, green: 0.231, blue: 0.200)   // #0E3B33
    static let teal = Color(red: 0.122, green: 0.541, blue: 0.518)        // #1F8A84
    static let accent = Color(red: 0.361, green: 0.784, blue: 0.741)      // #5CC8BD
    /// Panel behind every block of text so it stays readable over the painting.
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
