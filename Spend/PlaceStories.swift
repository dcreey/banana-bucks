import Foundation
import NaturalLanguage
#if canImport(Translation)
import Translation
#endif

/// Real history for a trip's stories, pulled from Wikipedia when a week closes. Everything here is free: Wikipedia's
/// public API, and for Spanish Apple's on-device translation when its English-to-Spanish languages are installed,
/// otherwise the place's own Spanish Wikipedia article. The passage is saved with the closed week, so everyone on the
/// trip reads the same words and they stay readable offline.
enum PlaceStories {
    private static let userAgent = "BananaBucks/1.0 (iOS travel budgeting app)"

    /// A passage about one of the places, in both languages where possible. Places take turns from week to week; a place
    /// with nothing usable hands over to the next. Gives up after a few seconds so closing a week never hangs.
    static func passage(for places: [TripPlace], week: Int, seed: String, avoid: Set<String>) async -> PlaceHistory? {
        guard !places.isEmpty else { return nil }
        return await withDeadline(seconds: 6) {
            let start = max(week, 0)
            for offset in 0..<places.count {
                var place = places[(start + offset) % places.count]
                if place.wikiEN == nil && place.wikiES == nil {
                    let t = await titles(for: place)
                    place.wikiEN = t.en
                    place.wikiES = t.es
                }
                if let h = await history(of: place, seed: seed, avoid: avoid) { return h }
            }
            return nil
        }
    }

    /// The English and Spanish Wikipedia article titles for a place, skipping disambiguation pages.
    static func titles(for place: TripPlace) async -> (en: String?, es: String?) {
        let q = [place.name, place.detail].filter { !$0.isEmpty }.joined(separator: " ")
        guard let json = await get("en", ["action": "query", "generator": "search", "gsrsearch": q, "gsrlimit": "5",
                                          "prop": "pageprops|langlinks", "ppprop": "disambiguation", "lllang": "es"]),
              let pages = (json["query"] as? [String: Any])?["pages"] as? [[String: Any]] else { return (nil, nil) }
        let best = pages
            .filter { (($0["pageprops"] as? [String: Any])?["disambiguation"]) == nil }
            .min { ($0["index"] as? Int ?? 99) < ($1["index"] as? Int ?? 99) }
        guard let best, let title = best["title"] as? String else { return (nil, nil) }
        let es = (best["langlinks"] as? [[String: Any]])?.first?["title"] as? String
        return (title, es)
    }

    // MARK: Picking a passage

    private static func history(of place: TripPlace, seed: String, avoid: Set<String>) async -> PlaceHistory? {
        var en: (text: String, url: String)?
        if let title = place.wikiEN, let text = await article(title, lang: "en") {
            en = pick(from: text, lang: "en", seed: seed, avoid: avoid).map { ($0, pageURL(title, lang: "en")) }
        }
        var es: (text: String, url: String)?
        if let en, let translated = await toSpanish(en.text) {
            es = (translated, en.url)
        } else if let title = place.wikiES, let text = await article(title, lang: "es") {
            es = pick(from: text, lang: "es", seed: seed, avoid: avoid).map { ($0, pageURL(title, lang: "es")) }
        }
        guard en != nil || es != nil else { return nil }
        return PlaceHistory(place: place.name, en: en?.text, es: es?.text, urlEN: en?.url, urlES: es?.url)
    }

    private static let sectionWords: [String: [String]] = [
        "en": ["history", "economy", "economic", "trade", "commerce"],
        "es": ["historia", "economía", "economia", "comercio"],
    ]
    private static let moneyWords: [String: [String]] = [
        "en": ["trade", "merchant", "market", "bank", "tax", "wealth", "prosper", "poverty", "econom", "rebuil", "fire",
               "famine", "boom", "gold", "silver", "coin", "money", "debt", "crisis", "industry", "port", "silk", "price",
               "fortune", "bankrupt", "rebuilt", "guild", "craft", "festival"],
        "es": ["comerci", "mercader", "mercado", "banco", "impuesto", "riqueza", "prosper", "pobreza", "econom", "reconstru",
               "incendio", "hambruna", "auge", "oro", "plata", "moneda", "dinero", "deuda", "crisis", "industria", "puerto",
               "seda", "precio", "fortuna", "quiebra", "gremio", "artesan", "festival", "feria"],
    ]
    /// These are cheerful stories: passages about people dying, violence or atrocities are never picked. Each entry
    /// matches the start of a word; one ending in "$" matches a whole word only.
    private static let grimWords: [String: [String]] = [
        "en": ["kill", "died$", "dying$", "dead$", "death", "massacre", "murder", "arson", "suicide", "victim", "casualt",
               "executed$", "execution", "genocide", "slaughter", "bomb", "attack", "terror", "shooting", "shot$",
               "rape$", "raped$", "plague", "epidemic", "pandemic", "slave", "assassin", "injur", "wounded$", "war$",
               "wars$", "wartime$", "battle", "invasion", "invaded$", "famine", "riot$", "riots$", "atrocit", "tortur",
               "persecut", "holocaust", "fatal", "perish"],
        "es": ["mató$", "mataron$", "matanza", "muert", "murió$", "murieron$", "falleci", "masacre", "asesin", "suicid",
               "víctima", "victima", "ejecutad", "ejecución$", "genocidio", "bombarde", "atentado", "ataque", "terroris",
               "violación$", "violada", "peste$", "epidemia", "pandemia", "esclav", "herid", "guerra", "batalla",
               "invasi", "hambruna", "motín$", "tortur", "persecu", "holocausto", "pereci"],
    ]

    private static let yearRegex = try? NSRegularExpression(pattern: "\\b(1[0-9]{3}|20[0-2][0-9]|[5-9][0-9]{2})\\b")

    /// One or two sentences from the article's history or economy sections that carry a year, preferring ones about money,
    /// trade, booms and busts. The same week (seed) always picks the same passage; passages already told are skipped.
    static func pick(from article: String, lang: String, seed: String, avoid: Set<String>) -> String? {
        let words = sectionWords[lang] ?? [], money = moneyWords[lang] ?? []
        let grimPattern = (grimWords[lang] ?? []).map {
            $0.hasSuffix("$") ? NSRegularExpression.escapedPattern(for: String($0.dropLast())) + "\\b"
                              : NSRegularExpression.escapedPattern(for: $0)
        }.joined(separator: "|")
        let grim = grimPattern.isEmpty ? nil : try? NSRegularExpression(pattern: "\\b(" + grimPattern + ")", options: .caseInsensitive)
        var inSection = false
        var paragraphs: [String] = []
        for line in article.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("==") {
                let level = trimmed.prefix { $0 == "=" }.count
                let heading = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "= ")).lowercased()
                if level == 2 { inSection = words.contains { heading.contains($0) } }
                continue
            }
            if inSection, trimmed.count > 80 { paragraphs.append(trimmed) }
        }
        var candidates: [(text: String, score: Int)] = []
        for p in paragraphs {
            let sentences = split(p, lang: lang)
            for (i, s) in sentences.enumerated() {
                guard (70...320).contains(s.count), s.first?.isUppercase == true,
                      yearRegex?.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil else { continue }
                var text = s
                if text.count < 200, i + 1 < sentences.count, text.count + sentences[i + 1].count < 360 {
                    text += " " + sentences[i + 1]
                }
                guard !avoid.contains(text),
                      grim?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil else { continue }
                let lower = text.lowercased()
                candidates.append((text, money.filter { lower.contains($0) }.count))
            }
        }
        guard !candidates.isEmpty else { return nil }
        let best = candidates.enumerated()
            .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            .prefix(8).map(\.element.text)
        return best[Int(stableHash(seed) % UInt64(best.count))]
    }

    private static func split(_ text: String, lang: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.setLanguage(lang == "es" ? .spanish : .english)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex).map {
            text[$0].trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// FNV-1a: the same on every phone, unlike `hashValue`.
    private static func stableHash(_ s: String) -> UInt64 {
        s.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }

    // MARK: Spanish

    /// English to Spanish with Apple's on-device translation, when those languages are already on the phone (iOS 26+).
    /// Nil otherwise, and the Spanish Wikipedia article is used instead.
    private static func toSpanish(_ text: String) async -> String? {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "noTranslate") { return nil }
        #endif
        #if canImport(Translation)
        if #available(iOS 26.0, *) {
            let en = Locale.Language(identifier: "en"), es = Locale.Language(identifier: "es")
            guard await LanguageAvailability().status(from: en, to: es) == .installed else { return nil }
            let session = TranslationSession(installedSource: en, target: es)
            return try? await session.translate(text).targetText
        }
        #endif
        return nil
    }

    // MARK: Wikipedia

    private static func article(_ title: String, lang: String) async -> String? {
        guard let json = await get(lang, ["action": "query", "prop": "extracts", "explaintext": "1",
                                          "exsectionformat": "wiki", "redirects": "1", "titles": title]),
              let pages = (json["query"] as? [String: Any])?["pages"] as? [[String: Any]] else { return nil }
        return pages.first?["extract"] as? String
    }

    private static func pageURL(_ title: String, lang: String) -> String {
        let path = title.replacingOccurrences(of: " ", with: "_")
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title
        return "https://\(lang).wikipedia.org/wiki/\(path)"
    }

    private static func get(_ lang: String, _ params: [String: String]) async -> [String: Any]? {
        var c = URLComponents(string: "https://\(lang).wikipedia.org/w/api.php")
        c?.queryItems = (params.merging(["format": "json", "formatversion": "2"]) { a, _ in a })
            .sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = c?.url else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// Runs `work`, or gives up with nil after `seconds`.
    private static func withDeadline<T: Sendable>(seconds: Double, _ work: @escaping @Sendable () async -> T?) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await work() }
            group.addTask { try? await Task.sleep(for: .seconds(seconds)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
