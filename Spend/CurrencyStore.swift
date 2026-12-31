import Foundation
import Observation

/// Exchange rates (free open.er-api.com feed, no key), cached locally. Saving an expense never
/// waits on the network: it uses the cached rate, or a built-in estimate if nothing was ever fetched.
@MainActor @Observable final class CurrencyStore {
    private(set) var rates: [String: Double]
    private(set) var updated: Date?
    private(set) var recents: [String]
    private(set) var isRefreshing = false

    private let defaults = UserDefaults.standard

    /// Rough fallbacks (units per USD) so offline-first-launch entry still converts. Accuracy is not critical.
    static let fallback: [String: Double] = [
        "USD": 1, "EUR": 0.92, "GBP": 0.79, "MXN": 18.5, "CAD": 1.37, "AUD": 1.5, "NZD": 1.65,
        "JPY": 150, "CNY": 7.2, "INR": 84, "KRW": 1350, "CHF": 0.88, "BRL": 5.5, "COP": 4100,
        "ARS": 1000, "CLP": 950, "PEN": 3.75, "THB": 35, "VND": 25000, "IDR": 15800, "PHP": 57,
        "SGD": 1.33, "HKD": 7.8, "TWD": 32, "TRY": 34, "ZAR": 18, "SEK": 10.5, "NOK": 10.8,
        "DKK": 6.9, "PLN": 4, "CZK": 23, "HUF": 360, "ILS": 3.7, "AED": 3.67, "EGP": 49, "MAD": 9.8,
    ]

    /// The feed's rates over the estimates. A rate of zero or less (or non-finite) is a mistake in the feed: converting with it would divide by zero.
    private static func withFallback(_ feed: [String: Double]) -> [String: Double] {
        fallback.merging(feed.filter { $0.value > 0 && $0.value.isFinite }) { _, new in new }
    }

    init() {
        if let data = defaults.data(forKey: "rates"),
           let cached = try? JSONDecoder().decode([String: Double].self, from: data) {
            rates = Self.withFallback(cached)
        } else {
            rates = Self.fallback
        }
        updated = defaults.object(forKey: "ratesUpdated") as? Date
        recents = defaults.stringArray(forKey: "recentCurrencies") ?? ["USD", "MXN", "EUR"]
    }

    var lastUsed: String { recents.first ?? "USD" }
    var allCodes: [String] { rates.keys.sorted() }

    func rate(for code: String) -> Double { rates[code] ?? 1 }

    func noteUsed(_ code: String) {
        recents.removeAll { $0 == code }
        recents.insert(code, at: 0)
        recents = Array(recents.prefix(5))
        defaults.set(recents, forKey: "recentCurrencies")
    }

    func refreshIfStale() async {
        if let updated, Date().timeIntervalSince(updated) < 12 * 3600 { return }
        await refresh()
    }

    func refresh() async {
        guard !isRefreshing, let url = URL(string: "https://open.er-api.com/v6/latest/USD") else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        struct Response: Decodable { let result: String; let rates: [String: Double] }
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let r = try? JSONDecoder().decode(Response.self, from: data),
              r.result == "success", let eur = r.rates["EUR"], eur > 0, eur.isFinite else { return }
        let valid = r.rates.filter { $0.value > 0 && $0.value.isFinite }
        rates = Self.withFallback(valid)
        updated = Date()
        defaults.set(try? JSONEncoder().encode(valid), forKey: "rates")
        defaults.set(updated, forKey: "ratesUpdated")
    }
}
