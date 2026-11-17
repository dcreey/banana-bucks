import Foundation

/// A piece of story text in both languages.
struct LText: Decodable, Hashable {
    let en: String
    let es: String
    func callAsFunction(_ lang: AppLanguage) -> String { lang == .es ? es : en }
}

struct Chapter: Decodable {
    let title: LText
    let previously: LText
    let story: LText
    let moral: LText
}

struct SagaEnding: Decodable {
    let title: LText
    let story: LText
}

/// How Bunchville is doing, with the paragraph that opens a story told while the town is like this and the paragraph
/// that closes a story whose week left it like this.
struct TownTier: Decodable {
    let name: LText
    let caption: LText
    let opening: LText
    let closingGood: LText
    let closingOver: LText
}

/// "The Bananas of Bunchville", loaded from Saga.json: two runs of ten chapters, one told in order for weeks closed
/// under budget and one for weeks closed over, plus what the town says at each level of prosperity.
struct SagaBook: Decodable {
    let seriesTitle: LText
    let over: [Chapter]
    let good: [Chapter]
    let overEnding: SagaEnding
    let goodEnding: SagaEnding
    let tiers: [TownTier]
}

enum Outcome: String, Codable { case good, over }

/// One story on a trip: the closed week it belongs to, which run and chapter it tells (0 once that run has been told
/// in full), how far under or over the week was, how the town stood before and after, and the real history passage
/// recorded with the week, if any.
struct SagaEntry: Identifiable, Hashable {
    var key: String
    var outcome: Outcome
    var number: Int
    var amount: Double?
    var from: Date
    var to: Date
    var before: Int
    var after: Int
    var history: PlaceHistory?
    var id: String { key }
}

enum Saga {
    static let book: SagaBook = {
        guard let url = Bundle.main.url(forResource: "Saga", withExtension: "json"),
              let data = try? Data(contentsOf: url), let book = try? JSONDecoder().decode(SagaBook.self, from: data)
        else { fatalError("Saga.json is missing or malformed") }
        return book
    }()

    static var chapterCount: Int { book.over.count }

    // MARK: The town

    /// The town's health runs from -7 to 7: each week under budget adds one, each week over takes one away. The cap
    /// means a long run either way can be turned around, and the most recent weeks always count.
    static let healthRange = -7...7

    /// Seven levels, from broke (0) to a golden age (6). The thresholds:
    /// - 0 (getting by): where everyone starts, or an even mix of good and bad weeks.
    /// - -1...-2 (pinched): one or two bad weeks show, but the town is far from broke.
    /// - -3...-5 (hard times): five bad weeks in a row and things are not great.
    /// - -6 and below (broke): nothing but bad weeks.
    /// - 1...2 (comfortable): two good weeks and one bad one land here...
    /// - 3...5 (thriving): ...while three good weeks in a row land here.
    /// - 6 and above (golden age): a long run of good weeks.
    static func tier(_ health: Int) -> Int {
        switch health {
        case ...(-6): 0
        case -5...(-3): 1
        case -2...(-1): 2
        case 0: 3
        case 1...2: 4
        case 3...5: 5
        default: 6
        }
    }

    // MARK: A trip's stories

    /// Every story on a trip, oldest first. Worked out from the trip's closed weeks (its shared record on a shared trip),
    /// so every phone on the trip, late joiners included, gets exactly the same chapters, town and history.
    @MainActor static func entries(for trip: Trip) -> [SagaEntry] {
        #if DEBUG
        if let fake = debugEntries() { return fake }
        #endif
        var health = 0, good = 0, over = 0
        return EventLog.closedWeeks(in: trip).map { key, snap in
            let outcome: Outcome = snap.over > 0 ? .over : .good
            let told = outcome == .good ? good : over
            if outcome == .good { good += 1 } else { over += 1 }
            let before = health
            health = min(healthRange.upperBound, max(healthRange.lowerBound, health + (outcome == .good ? 1 : -1)))
            return SagaEntry(key: key, outcome: outcome, number: told < chapterCount ? told + 1 : 0, amount: abs(snap.over),
                             from: snap.from, to: snap.to, before: before, after: health, history: snap.history)
        }
    }

    static func health(_ entries: [SagaEntry]) -> Int { entries.last?.after ?? 0 }

    static func chapter(_ e: SagaEntry) -> Chapter? {
        guard e.number > 0 else { return nil }
        return (e.outcome == .good ? book.good : book.over)[e.number - 1]
    }

    static func ending(_ e: SagaEntry) -> SagaEnding { e.outcome == .good ? book.goodEnding : book.overEnding }

    static func title(_ e: SagaEntry) -> LText { chapter(e)?.title ?? ending(e).title }

    #if DEBUG
    /// `-sagaHistory GGO` stands in for every trip's history (G = under budget, O = over) so the town can be seen at any level.
    private static func debugEntries() -> [SagaEntry]? {
        guard let pattern = UserDefaults.standard.string(forKey: "sagaHistory") else { return nil }
        var health = 0, good = 0, over = 0
        return pattern.uppercased().enumerated().map { i, c in
            let outcome: Outcome = c == "G" ? .good : .over
            let told = outcome == .good ? good : over
            if outcome == .good { good += 1 } else { over += 1 }
            let before = health
            health = min(healthRange.upperBound, max(healthRange.lowerBound, health + (outcome == .good ? 1 : -1)))
            let day = Date(timeIntervalSince1970: 1_700_000_000 + Double(i) * 7 * 86400)
            return SagaEntry(key: "debug|\(i)", outcome: outcome, number: told < chapterCount ? told + 1 : 0, amount: 42.5,
                             from: day, to: day.addingTimeInterval(6 * 86400), before: before, after: health, history: nil)
        }
    }
    #endif
}
