import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case es = "es-MX", en = "en"
    var id: String { rawValue }
    var label: String { self == .es ? "Español (México)" : "English" }
    var locale: Locale { Locale(identifier: rawValue) }
    var other: AppLanguage { self == .es ? .en : .es }
}

/// Spanish (Mexico) is the default; the choice is stored under "language" and changed in Settings.
/// Views that show strings built in code (not `Text("literal")`) read `@AppStorage("language")` so they refresh.
enum Lang {
    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .es
    }
    static var locale: Locale { current.locale }

    private static func bundle(for lang: AppLanguage) -> Bundle {
        Bundle.main.path(forResource: lang.rawValue, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }

    static func tr(_ key: String, _ args: CVarArg...) -> String {
        let format = bundle(for: current).localizedString(forKey: key, value: key, table: nil)
        return args.isEmpty ? format : String(format: format, locale: locale, arguments: args)
    }

    /// A string in a chosen language, whatever the app is set to (used to read a story in the other language).
    static func text(_ key: String, in lang: AppLanguage) -> String {
        bundle(for: lang).localizedString(forKey: key, value: key, table: nil)
    }

}

func tr(_ key: String, _ args: CVarArg...) -> String {
    let format = Lang.tr(key)
    return args.isEmpty ? format : String(format: format, locale: Lang.locale, arguments: args)
}
