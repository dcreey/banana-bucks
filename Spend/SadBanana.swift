import SwiftUI
import SwiftData

/// A banana with drooping eyes and a frown, crying under a small rain cloud.
struct SadBanana: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                rain(t)
                banana(t)
                    .rotationEffect(.degrees(sin(t * 1.1) * 3), anchor: .top)
                    .offset(y: 38)
            }
            .frame(width: 260, height: 250)
        }
    }

    private func banana(_ t: Double) -> some View {
        ZStack {
            Crescent().fill(LinearGradient(colors: [Color(red: 0.93, green: 0.80, blue: 0.22), Color(red: 0.78, green: 0.62, blue: 0.10)],
                                           startPoint: .top, endPoint: .bottom))
            Crescent().stroke(Color(red: 0.35, green: 0.24, blue: 0.06), lineWidth: 4)
            // stem (top left) and the dark tip (right)
            Capsule().fill(Color(red: 0.35, green: 0.24, blue: 0.06)).frame(width: 12, height: 22)
                .rotationEffect(.degrees(-24)).offset(x: -112, y: -50)
            Circle().fill(Color(red: 0.35, green: 0.24, blue: 0.06)).frame(width: 10, height: 10).offset(x: 112, y: -22)
            face(t)
        }
        .frame(width: 240, height: 120)
        .rotationEffect(.degrees(-8))
    }

    private func face(_ t: Double) -> some View {
        let tearPhase = t.truncatingRemainder(dividingBy: 1.4) / 1.4
        return ZStack {
            // eyes: wide, glassy, looking down
            ForEach([-26.0, 26.0], id: \.self) { x in
                ZStack {
                    Circle().fill(.white).frame(width: 22, height: 22)
                    Circle().fill(Color(red: 0.12, green: 0.1, blue: 0.1)).frame(width: 10, height: 10).offset(y: 4)
                    Circle().fill(.white).frame(width: 4, height: 4).offset(x: -2, y: 1)
                }
                .offset(x: x, y: -4)
                // tears
                Capsule().fill(Color(red: 0.55, green: 0.8, blue: 1.0).opacity(1 - tearPhase))
                    .frame(width: 6, height: 10)
                    .offset(x: x + (x < 0 ? -9 : 9), y: 10 + tearPhase * 40)
            }
            // worried brows, slanting up toward the middle
            Capsule().fill(Color(red: 0.35, green: 0.24, blue: 0.06)).frame(width: 22, height: 4)
                .rotationEffect(.degrees(-18)).offset(x: -26, y: -20)
            Capsule().fill(Color(red: 0.35, green: 0.24, blue: 0.06)).frame(width: 22, height: 4)
                .rotationEffect(.degrees(18)).offset(x: 26, y: -20)
            // frown
            Frown().stroke(Color(red: 0.35, green: 0.24, blue: 0.06), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .frame(width: 34, height: 12).offset(y: 24)
        }
        .offset(y: 14)
    }

    private func rain(_ t: Double) -> some View {
        ZStack {
            ZStack {
                Circle().frame(width: 54, height: 54).offset(x: -38, y: 6)
                Circle().frame(width: 74, height: 74).offset(x: 0, y: -8)
                Circle().frame(width: 54, height: 54).offset(x: 40, y: 6)
                Capsule().frame(width: 150, height: 40).offset(y: 18)
            }
            .foregroundStyle(Color(red: 0.42, green: 0.46, blue: 0.56))
            .offset(y: -92)
            ForEach(0..<9, id: \.self) { i in
                let speed = 0.7 + Double(i % 3) * 0.22
                let phase = (t * speed + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
                Capsule().fill(Color(red: 0.55, green: 0.75, blue: 0.95).opacity(0.8 * (1 - phase)))
                    .frame(width: 3, height: 12)
                    .offset(x: -60 + Double(i) * 15, y: -62 + phase * 150)
            }
        }
    }
}

/// A banana lying on its back: a thick arc, fatter in the middle.
private struct Crescent: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height
        p.move(to: CGPoint(x: 0.03 * w, y: 0.06 * h))
        p.addCurve(to: CGPoint(x: 0.97 * w, y: 0.30 * h),
                   control1: CGPoint(x: 0.10 * w, y: 1.12 * h), control2: CGPoint(x: 0.80 * w, y: 1.22 * h))
        p.addCurve(to: CGPoint(x: 0.03 * w, y: 0.06 * h),
                   control1: CGPoint(x: 0.78 * w, y: 0.60 * h), control2: CGPoint(x: 0.22 * w, y: 0.52 * h))
        p.closeSubpath()
        return p
    }
}

private struct Frown: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.midX, y: -rect.height * 0.5))
        return p
    }
}

/// One chapter's text, in either language. `over` fills the {amount} moment (nil when it isn't known any more).
struct ChapterText: View {
    let number: Int
    let chapter: Chapter
    let over: Double?
    let lang: AppLanguage

    private func t(_ key: String) -> String { Lang.text(key, in: lang) }

    var body: some View {
        let amount = over.map { usd($0) } ?? t("the amount you went over")
        VStack(spacing: 14) {
            Text(t(Saga.seriesTitle).uppercased() + " · " + String(format: t("Chapter %lld of %lld"), number, Saga.chapters.count))
                .font(.caption.weight(.semibold)).tracking(1).foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center).padding(.top, 8)
            Text(t(chapter.title)).font(.title3.weight(.bold)).foregroundStyle(.white).multilineTextAlignment(.center)
            if !chapter.previously.isEmpty {
                Text(t("Previously") + ": " + t(chapter.previously))
                    .font(.footnote.italic()).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(t(chapter.story).replacingOccurrences(of: "{amount}", with: amount).components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph).font(.body).lineSpacing(4).foregroundStyle(.white.opacity(0.92))
                }
            }
            .padding(.top, 6)
            Text(t(chapter.moral)).font(.callout.italic().weight(.semibold)).foregroundStyle(Theme.yellow)
                .multilineTextAlignment(.center).padding(.top, 8)
        }
    }
}

/// Shown instead of a chapter once all ten have been told.
struct EndingText: View {
    let over: Double
    let lang: AppLanguage
    private func t(_ key: String) -> String { Lang.text(key, in: lang) }

    var body: some View {
        VStack(spacing: 14) {
            Text(t(Saga.seriesTitle).uppercased()).font(.caption.weight(.semibold)).tracking(1)
                .foregroundStyle(.white.opacity(0.55)).padding(.top, 8)
            Text(t(Saga.endingTitle)).font(.title3.weight(.bold)).foregroundStyle(.white).multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(t(Saga.ending).replacingOccurrences(of: "{amount}", with: usd(over)).components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, p in
                    Text(p).font(.body).lineSpacing(4).foregroundStyle(.white.opacity(0.92))
                }
            }
            .padding(.top, 6)
        }
    }
}

/// Switches a story between the app's language and the other one.
struct TranslateButton: View {
    @Binding var lang: AppLanguage
    var body: some View {
        Button { withAnimation { lang = lang.other } } label: {
            Label(lang.other.label, systemImage: "globe")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(0.12)))
                .foregroundStyle(.white)
        }
    }
}

/// The overlay itself: dimmed screen, the banana, how far over, and the next chapter of the saga.
struct SadBananaStory: View {
    let over: Double
    let onDone: () -> Void
    @State private var current: (number: Int, chapter: Chapter)?
    @State private var lang = Lang.current
    @State private var arrived = false
    @State private var typed = ""
    @FocusState private var typing: Bool

    init(over: Double, onDone: @escaping () -> Void) {
        self.over = over
        self.onDone = onDone
        _current = State(initialValue: Saga.next(over: over))
    }

    /// What has to be typed to move on, in the language being read.
    private var phrase: String { Lang.text("I'll do better", in: lang) }

    /// Capitals, accents, curly quotes and a trailing full stop do not count against the user.
    private func normalized(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{2019}", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters.subtracting(CharacterSet(charactersIn: "'"))))
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: lang.locale)
    }

    private var confirmed: Bool { normalized(typed) == normalized(phrase) }

    var body: some View {
        ZStack {
            Color(red: 0.07, green: 0.09, blue: 0.15).opacity(0.95).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    SadBanana().scaleEffect(arrived ? 1 : 0.4).opacity(arrived ? 1 : 0)
                    Text(String(format: Lang.text("Over budget by %@", in: lang), usd(over)))
                        .font(.title2.weight(.bold)).foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.5))
                    TranslateButton(lang: $lang)
                    if let current {
                        ChapterText(number: current.number, chapter: current.chapter, over: over, lang: lang)
                    } else {
                        EndingText(over: over, lang: lang)
                    }
                    // The way out is at the very end, so the whole story has to be scrolled past to reach it.
                    VStack(spacing: 12) {
                        Text(String(format: Lang.text("To keep going, type: %@", in: lang), phrase)).font(.footnote).foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                        TextField(phrase, text: $typed)
                            .focused($typing)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .submitLabel(.done)
                            .multilineTextAlignment(.center)
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.1)))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(confirmed ? Theme.yellow : Color.white.opacity(0.2), lineWidth: 1.5))
                            .foregroundStyle(.white)
                        Button(Lang.text("Continue", in: lang)) { onDone() }.buttonStyle(YellowButtonStyle()).disabled(!confirmed)
                    }
                    .padding(.top, 30)
                    Spacer(minLength: 150)       // clears the tab bar and the keyboard
                }
                .padding(.horizontal, 24).padding(.top, 36)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .transition(.opacity)
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.55)) { arrived = true } }
    }
}

/// Every chapter unlocked so far, to reread any time.
struct SagaLibrary: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(0..<Saga.unlocked, id: \.self) { i in
                        NavigationLink { SagaReader(number: i + 1) } label: {
                            HStack(spacing: 12) {
                                Text("\(i + 1)").font(.headline).frame(width: 30, height: 30)
                                    .background(Circle().fill(Theme.yellow)).foregroundStyle(.black)
                                Text(tr(Saga.chapters[i].title))
                            }
                        }
                        .listRowBackground(Theme.card)
                    }
                } footer: {
                    Text(tr("%lld of %lld chapters unlocked. A new one unlocks each time you close a week over budget.", Saga.unlocked, Saga.chapters.count))
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(tr(Saga.seriesTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
}

/// A chapter on its own page, with the option to read it in the other language.
struct SagaReader: View {
    let number: Int
    @State private var lang = Lang.current

    var body: some View {
        ZStack {
            Color(red: 0.07, green: 0.09, blue: 0.15).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    TranslateButton(lang: $lang)
                    ChapterText(number: number, chapter: Saga.chapters[number - 1], over: Saga.amount(for: number), lang: lang)
                    Spacer(minLength: 60)
                }
                .padding(.horizontal, 24).padding(.top, 16)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

/// A friend closed a week over budget on a shared trip: the sad banana and who it was.
struct FriendSadBanana: View {
    let item: EventLog.PendingOver
    let tripName: String
    let onDone: () -> Void
    @State private var arrived = false

    var body: some View {
        ZStack {
            Color(red: 0.07, green: 0.09, blue: 0.15).opacity(0.95).ignoresSafeArea()
            VStack(spacing: 16) {
                Spacer()
                SadBanana().scaleEffect(arrived ? 1 : 0.4).opacity(arrived ? 1 : 0)
                Text(tr("%@ went over budget by %@", item.name, usd(item.over)))
                    .font(.title2.weight(.bold)).foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.5))
                    .multilineTextAlignment(.center)
                Text(tr("%@ · %@", tripName, range(item.from, item.to))).font(.subheadline).foregroundStyle(.white.opacity(0.7))
                Spacer()
                Button("Continue") { onDone() }.buttonStyle(YellowButtonStyle()).padding(.bottom, 100)
            }
            .padding(.horizontal, 24)
        }
        .transition(.opacity)
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.55)) { arrived = true } }
    }
}

/// The weeks that were closed over budget on a shared trip, by whom.
struct WeeksOverCard: View {
    let trip: Trip
    @Query private var events: [ExpenseEvent]

    init(trip: Trip) {
        self.trip = trip
        let id = trip.id.uuidString
        _events = Query(filter: #Predicate<ExpenseEvent> { $0.scope == id && $0.entityKind == "weekClose" })
    }

    var body: some View {
        let rows = events.isEmpty ? [] : EventLog.weeksOver(in: trip)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Label("Weeks closed over budget", systemImage: "cloud.rain.fill").font(.headline)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.mine ? tr("You") : r.who).font(.subheadline.weight(.semibold))
                            Text(range(r.snap.from, r.snap.to)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(usd(r.snap.over)).font(.subheadline.weight(.bold)).foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.5))
                    }
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        }
    }
}
