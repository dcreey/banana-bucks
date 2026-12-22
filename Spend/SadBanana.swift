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

/// A banana grinning under a smiling sun: the under-budget twin of `SadBanana`.
struct HappyBanana: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                sun(t).offset(x: 70, y: -80)
                banana
                    .rotationEffect(.degrees(sin(t * 2.2) * 5))
                    .offset(y: 38 - abs(sin(t * 2.2)) * 10)
            }
            .frame(width: 260, height: 250)
        }
    }

    private var banana: some View {
        ZStack {
            Crescent().fill(LinearGradient(colors: [Color(red: 1.0, green: 0.88, blue: 0.3), Color(red: 0.93, green: 0.74, blue: 0.12)],
                                           startPoint: .top, endPoint: .bottom))
            Crescent().stroke(Color(red: 0.35, green: 0.24, blue: 0.06), lineWidth: 4)
            Capsule().fill(Color(red: 0.35, green: 0.24, blue: 0.06)).frame(width: 12, height: 22)
                .rotationEffect(.degrees(-24)).offset(x: -112, y: -50)
            Circle().fill(Color(red: 0.35, green: 0.24, blue: 0.06)).frame(width: 10, height: 10).offset(x: 112, y: -22)
            ZStack {
                // happy, squinting eyes
                ForEach([-26.0, 26.0], id: \.self) { x in
                    Frown().stroke(Color(red: 0.2, green: 0.14, blue: 0.05), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .frame(width: 18, height: 8).offset(x: x, y: -6)
                }
                // rosy cheeks
                ForEach([-40.0, 40.0], id: \.self) { x in
                    Circle().fill(Color(red: 1.0, green: 0.55, blue: 0.5).opacity(0.5)).frame(width: 14, height: 9).offset(x: x, y: 8)
                }
                // big grin
                Frown().fill(Color(red: 0.45, green: 0.15, blue: 0.1))
                    .frame(width: 40, height: 16).scaleEffect(y: -1).offset(y: 18)
                Frown().stroke(Color(red: 0.35, green: 0.24, blue: 0.06), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: 40, height: 16).scaleEffect(y: -1).offset(y: 18)
            }
            .offset(y: 14)
        }
        .frame(width: 240, height: 120)
        .rotationEffect(.degrees(-8))
    }

    private func sun(_ t: Double) -> some View {
        ZStack {
            ForEach(0..<10, id: \.self) { i in
                Capsule().fill(Color(red: 1.0, green: 0.8, blue: 0.25))
                    .frame(width: 5, height: 16).offset(y: -44)
                    .rotationEffect(.degrees(Double(i) * 36 + t * 20))
            }
            Circle().fill(Color(red: 1.0, green: 0.85, blue: 0.3)).frame(width: 64, height: 64)
            HStack(spacing: 14) { Circle().frame(width: 6, height: 6); Circle().frame(width: 6, height: 6) }
                .foregroundStyle(Color(red: 0.45, green: 0.3, blue: 0.05)).offset(y: -5)
            Frown().stroke(Color(red: 0.45, green: 0.3, blue: 0.05), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .frame(width: 22, height: 7).scaleEffect(y: -1).offset(y: 9)
        }
    }
}

/// The text of one story: the town as it stood, the chapter (or the ending, once a run is used up), what the week
/// did to the town, a passage of real history from one of the trip's places when one was found, and the moral.
struct StoryText: View {
    let entry: SagaEntry
    let lang: AppLanguage

    private func t(_ key: String) -> String { Lang.text(key, in: lang) }
    private var good: Bool { entry.outcome == .good }

    private func paragraphs(_ text: String) -> some View {
        let amount = entry.amount.map { usd(abs($0)) } ?? t(good ? "the amount you came in under" : "the amount you went over")
        return ForEach(Array(text.replacingOccurrences(of: "{amount}", with: amount).components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, p in
            Text(p).font(.body).lineSpacing(4).foregroundStyle(.white.opacity(0.92))
        }
    }

    private func town(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 14) { paragraphs(text) }
            .italic().padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))
    }

    /// The real history passage, in the language being read if we have it, credited to Wikipedia as its licence asks.
    @ViewBuilder private func history(_ h: PlaceHistory) -> some View {
        let text = lang == .es ? (h.es ?? h.en) : (h.en ?? h.es)
        let link = (lang == .es ? (h.urlES ?? h.urlEN) : (h.urlEN ?? h.urlES)).flatMap(URL.init(string:))
        if let text {
            VStack(alignment: .leading, spacing: 8) {
                Label(String(format: t("A true story from %@"), h.place), systemImage: "building.columns.fill")
                    .font(.caption.weight(.bold)).foregroundStyle(Theme.yellow)
                Text(text).font(.body).lineSpacing(4).foregroundStyle(.white.opacity(0.92))
                if let link {
                    Link(destination: link) {
                        Label(t("From Wikipedia"), systemImage: "arrow.up.right.square").font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).stroke(Theme.yellow.opacity(0.35), lineWidth: 1))
        }
    }

    var body: some View {
        let chapter = Saga.chapter(entry)
        let before = Saga.book.tiers[Saga.tier(entry.before)], after = Saga.book.tiers[Saga.tier(entry.after)]
        VStack(spacing: 14) {
            Text(Saga.book.seriesTitle(lang).uppercased()
                 + (entry.number > 0 ? " · " + String(format: t("Chapter %lld of %lld"), entry.number, Saga.chapterCount) : ""))
                .font(.caption.weight(.semibold)).tracking(1).foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center).padding(.top, 8)
            OutcomeTag(outcome: entry.outcome, lang: lang)
            Text(Saga.title(entry)(lang)).font(.title3.weight(.bold)).foregroundStyle(.white).multilineTextAlignment(.center)
            if let chapter, !chapter.previously.en.isEmpty {
                Text(t("Previously") + ": " + chapter.previously(lang))
                    .font(.footnote.italic()).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 14) {
                town(before.opening(lang))
                paragraphs(chapter?.story(lang) ?? Saga.ending(entry).story(lang))
                if let h = entry.history { history(h) }
                town(good ? after.closingGood(lang) : after.closingOver(lang))
            }
            .padding(.top, 6)
            if let chapter {
                Text(chapter.moral(lang)).font(.callout.italic().weight(.semibold)).foregroundStyle(Theme.yellow)
                    .multilineTextAlignment(.center).padding(.top, 8)
            }
        }
    }
}

/// "Good week" in green or "Over budget" in coral.
struct OutcomeTag: View {
    let outcome: Outcome
    var lang: AppLanguage = Lang.current
    var body: some View {
        let good = outcome == .good
        Label(Lang.text(good ? "Good week" : "Over budget", in: lang), systemImage: good ? "sun.max.fill" : "cloud.rain.fill")
            .font(.caption.weight(.bold))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill((good ? Color(red: 0.45, green: 0.85, blue: 0.5) : Color(red: 1.0, green: 0.55, blue: 0.5)).opacity(0.2)))
            .foregroundStyle(good ? Color(red: 0.55, green: 0.92, blue: 0.6) : Color(red: 1.0, green: 0.62, blue: 0.58))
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

/// The overlay for a closed week: dimmed screen, the sad or happy banana, how far over or under, and the story.
/// Over budget, the way out needs "I'll do better" typed; under budget, Continue is enough.
struct BananaStory: View {
    let entry: SagaEntry
    let onDone: () -> Void
    @State private var lang = Lang.current
    @State private var arrived = false
    @State private var typed = ""
    @FocusState private var typing: Bool

    private var good: Bool { entry.outcome == .good }

    /// What has to be typed to move on, in the language being read.
    private var phrase: String { Lang.text("I'll do better", in: lang) }

    /// Capitals, accents, curly quotes and a trailing full stop do not count against the user.
    private func normalized(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{2019}", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters.subtracting(CharacterSet(charactersIn: "'"))))
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: lang.locale)
    }

    private var confirmed: Bool { good || normalized(typed) == normalized(phrase) }

    var body: some View {
        ZStack {
            (good ? Color(red: 0.05, green: 0.16, blue: 0.12) : Color(red: 0.07, green: 0.09, blue: 0.15)).opacity(0.96).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    Group { if good { HappyBanana() } else { SadBanana() } }
                        .scaleEffect(arrived ? 1 : 0.4).opacity(arrived ? 1 : 0)
                    Text(String(format: Lang.text(good ? "Under budget by %@" : "Over budget by %@", in: lang), usd(abs(entry.amount ?? 0))))
                        .font(.title2.weight(.bold))
                        .foregroundStyle(good ? Color(red: 0.55, green: 0.92, blue: 0.6) : Color(red: 1.0, green: 0.55, blue: 0.5))
                    TranslateButton(lang: $lang)
                    StoryText(entry: entry, lang: lang)
                    // The way out is at the very end, so the whole story has to be scrolled past to reach it.
                    VStack(spacing: 12) {
                        if !good {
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
                        }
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

/// Bunchville, drawn from how the town is doing: sun or rain clouds, lit or boarded-up windows, a fountain that flows
/// (with lemonade, in a golden age) or has run dry, and townsfolk who bounce or droop.
struct BunchvilleView: View {
    let health: Int

    private typealias RGB = (Double, Double, Double)
    private func mix(_ a: RGB, _ b: RGB, _ p: Double) -> Color {
        Color(red: a.0 + (b.0 - a.0) * p, green: a.1 + (b.1 - a.1) * p, blue: a.2 + (b.2 - a.2) * p)
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in draw(&ctx, size, t) }
        }
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let W = size.width, H = size.height
        let tier = Saga.tier(health)
        let p = Double(health - Saga.healthRange.lowerBound) / Double(Saga.healthRange.count - 1)
        let brown = Color(red: 0.35, green: 0.24, blue: 0.06)

        // sky
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
            Gradient(colors: [mix((0.36, 0.38, 0.45), (0.38, 0.68, 0.98), p), mix((0.6, 0.6, 0.62), (0.8, 0.93, 1.0), p)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: H * 0.65)))

        // sparkles in a golden age
        if tier == 6 {
            for i in 0..<9 {
                let tw = (sin(t * 3 + Double(i) * 1.7) + 1) / 2
                let c = CGPoint(x: W * (0.06 + Double(i) * 0.11), y: H * (0.08 + Double((i * 5) % 4) * 0.06))
                star(&ctx, c, 3 + tw * 3, Color.white.opacity(0.4 + tw * 0.6))
            }
        }

        // the sun, or clouds (and rain)
        if tier >= 3 {
            let c = CGPoint(x: W * 0.84, y: H * 0.2), r = 16 + Double(tier - 3) * 3
            for i in 0..<10 {
                let a = Double(i) * .pi / 5 + t * 0.4
                var ray = Path()
                ray.move(to: CGPoint(x: c.x + cos(a) * (r + 5), y: c.y + sin(a) * (r + 5)))
                ray.addLine(to: CGPoint(x: c.x + cos(a) * (r + 13), y: c.y + sin(a) * (r + 13)))
                ctx.stroke(ray, with: .color(Color(red: 1.0, green: 0.8, blue: 0.25)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(red: 1.0, green: 0.86, blue: 0.3)))
            face(&ctx, c, scale: r / 16, mood: 1, color: Color(red: 0.5, green: 0.32, blue: 0.05))
        }
        let clouds = tier >= 3 ? (tier == 3 ? 1 : 0) : 4 - tier
        for i in 0..<clouds {
            let x = (W * (0.2 + Double(i) * 0.3) + t * 6).truncatingRemainder(dividingBy: W + 120) - 60
            let y = H * (0.12 + Double(i % 2) * 0.07)
            let shade = tier >= 3 ? 0.97 : 0.4 + Double(tier) * 0.12
            cloud(&ctx, CGPoint(x: x, y: y), Color(white: shade))
            if tier <= 1 {
                for d in 0..<6 {
                    let ph = (t * 1.3 + Double(d) * 0.37 + Double(i)).truncatingRemainder(dividingBy: 1)
                    var drop = Path()
                    let dx = x - 24 + Double(d) * 10, dy = y + 14 + ph * H * 0.45
                    drop.move(to: CGPoint(x: dx, y: dy)); drop.addLine(to: CGPoint(x: dx - 1, y: dy + 7))
                    ctx.stroke(drop, with: .color(Color(red: 0.6, green: 0.75, blue: 0.95).opacity(1 - ph)), lineWidth: 2)
                }
            }
        }

        // the hill
        var hill = Path()
        hill.move(to: CGPoint(x: 0, y: H * 0.64))
        hill.addQuadCurve(to: CGPoint(x: W, y: H * 0.62), control: CGPoint(x: W / 2, y: H * 0.5))
        hill.addLine(to: CGPoint(x: W, y: H)); hill.addLine(to: CGPoint(x: 0, y: H)); hill.closeSubpath()
        ctx.fill(hill, with: .color(mix((0.55, 0.5, 0.33), (0.42, 0.75, 0.38), p)))

        // houses
        let walls: [RGB] = [(0.98, 0.84, 0.55), (0.72, 0.86, 0.98), (0.98, 0.72, 0.72), (0.78, 0.92, 0.72)]
        let xs = [0.07, 0.25, 0.63, 0.81]
        var roofTops: [CGPoint] = []
        for (i, fx) in xs.enumerated() {
            let w = 46.0, h = 34.0 + Double(i % 2) * 8, x = W * fx, base = H * 0.66
            let wall = walls[i]
            let faded: RGB = (wall.0 * 0.55 + 0.25, wall.1 * 0.5 + 0.22, wall.2 * 0.45 + 0.2)
            ctx.fill(Path(CGRect(x: x, y: base - h, width: w, height: h)), with: .color(mix(faded, wall, p)))
            var roof = Path()
            roof.move(to: CGPoint(x: x - 5, y: base - h)); roof.addLine(to: CGPoint(x: x + w / 2, y: base - h - 22))
            roof.addLine(to: CGPoint(x: x + w + 5, y: base - h)); roof.closeSubpath()
            let roofColor = tier == 6 ? Color(red: 0.95, green: 0.75, blue: 0.2) : mix((0.42, 0.33, 0.28), (0.82, 0.36, 0.3), p)
            ctx.fill(roof, with: .color(roofColor))
            roofTops.append(CGPoint(x: x + w / 2, y: base - h - 22))
            // a patched roof when broke
            if tier == 0 && i == 0 {
                ctx.fill(Path(CGRect(x: x + 8, y: base - h - 10, width: 10, height: 8)), with: .color(Color(red: 0.6, green: 0.55, blue: 0.45)))
            }
            // door
            ctx.fill(Path(roundedRect: CGRect(x: x + w / 2 - 6, y: base - 16, width: 12, height: 16), cornerRadius: 3), with: .color(brown.opacity(0.85)))
            // window: lit, dark, or boarded up
            let win = CGRect(x: x + 6, y: base - h + 8, width: 11, height: 11)
            let boarded = (tier <= 1 && i % 2 == 1) || (tier == 0 && i == 2)
            let lit = !boarded && tier >= 2 + (i % 2 == 0 ? 0 : 1) - (tier >= 4 ? 1 : 0)
            ctx.fill(Path(win), with: .color(lit ? Color(red: 1.0, green: 0.9, blue: 0.5) : Color(red: 0.25, green: 0.27, blue: 0.32)))
            if boarded {
                var planks = Path()
                planks.move(to: CGPoint(x: win.minX - 2, y: win.minY)); planks.addLine(to: CGPoint(x: win.maxX + 2, y: win.maxY))
                planks.move(to: CGPoint(x: win.maxX + 2, y: win.minY)); planks.addLine(to: CGPoint(x: win.minX - 2, y: win.maxY))
                ctx.stroke(planks, with: .color(Color(red: 0.55, green: 0.4, blue: 0.22)), lineWidth: 3)
            }
        }

        // bunting from roof to roof when thriving
        if tier >= 5 {
            let colors: [Color] = [.red, .yellow, .blue, .green, .orange, .pink]
            for (a, b) in zip(roofTops, roofTops.dropFirst()) where b.x - a.x < W * 0.3 {
                let n = 6
                for k in 0..<n {
                    let f = (Double(k) + 0.5) / Double(n)
                    let sag = sin(f * .pi) * 12
                    let c = CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f + sag + 4)
                    var flag = Path()
                    flag.move(to: CGPoint(x: c.x - 4, y: c.y)); flag.addLine(to: CGPoint(x: c.x + 4, y: c.y))
                    flag.addLine(to: CGPoint(x: c.x, y: c.y + 8)); flag.closeSubpath()
                    ctx.fill(flag, with: .color(colors[k % colors.count]))
                }
            }
        }

        // the fountain
        let fx = W / 2, fy = H * 0.74
        if tier >= 5 {
            for (k, c) in [Color.red, .orange, .yellow, .green, .blue].enumerated() {
                var arc = Path()
                arc.addArc(center: CGPoint(x: fx, y: fy - 18), radius: 44 - Double(k) * 4, startAngle: .degrees(195), endAngle: .degrees(345), clockwise: false)
                ctx.stroke(arc, with: .color(c.opacity(0.45)), lineWidth: 3.5)
            }
        }
        ctx.fill(Path(roundedRect: CGRect(x: fx - 36, y: fy - 6, width: 72, height: 18), cornerRadius: 6), with: .color(Color(white: 0.78)))
        ctx.fill(Path(CGRect(x: fx - 4, y: fy - 30, width: 8, height: 26)), with: .color(Color(white: 0.72)))
        ctx.fill(Path(roundedRect: CGRect(x: fx - 14, y: fy - 34, width: 28, height: 7), cornerRadius: 3), with: .color(Color(white: 0.78)))
        let water = tier == 6 ? Color(red: 1.0, green: 0.92, blue: 0.45) : Color(red: 0.5, green: 0.8, blue: 1.0)
        if tier >= 3 {
            ctx.fill(Path(roundedRect: CGRect(x: fx - 32, y: fy - 4, width: 64, height: 6), cornerRadius: 3), with: .color(water))
            for d in 0..<14 {
                let ph = (t * 0.9 + Double(d) / 14).truncatingRemainder(dividingBy: 1)
                let side = d % 2 == 0 ? -1.0 : 1.0
                let x = fx + side * ph * 28, y = fy - 36 - sin(ph * .pi) * 14 + ph * 34
                ctx.fill(Path(ellipseIn: CGRect(x: x - 2, y: y - 2, width: 4, height: 4)), with: .color(water))
            }
        } else if tier == 2 {
            let ph = (t * 0.7).truncatingRemainder(dividingBy: 1)
            ctx.fill(Path(ellipseIn: CGRect(x: fx + 10, y: fy - 30 + ph * 26, width: 4, height: 5)), with: .color(water))
        } else {
            var crack = Path()
            crack.move(to: CGPoint(x: fx - 20, y: fy - 6)); crack.addLine(to: CGPoint(x: fx - 15, y: fy + 2)); crack.addLine(to: CGPoint(x: fx - 19, y: fy + 9))
            ctx.stroke(crack, with: .color(Color(white: 0.45)), lineWidth: 1.5)
        }

        // a tumbleweed when broke
        if tier == 0 {
            let x = (t * 35).truncatingRemainder(dividingBy: W + 40) - 20, y = H * 0.9 - abs(sin(t * 4)) * 8
            var weed = Path()
            for k in 0..<5 { weed.addEllipse(in: CGRect(x: -9, y: -6 + Double(k) * 0.5, width: 18, height: 12).applying(CGAffineTransform(rotationAngle: Double(k) * 0.7))) }
            ctx.stroke(weed.applying(CGAffineTransform(rotationAngle: t * 4)).applying(CGAffineTransform(translationX: x, y: y)),
                       with: .color(Color(red: 0.6, green: 0.45, blue: 0.25)), lineWidth: 1.2)
        }

        // the townsfolk
        let mood = p * 2 - 1
        for (i, fx) in [0.15, 0.34, 0.66, 0.85].enumerated() {
            let bounce = mood > 0 ? abs(sin(t * (2.5 + Double(i) * 0.3) + Double(i))) * 6 * mood : 0
            let droop = mood < 0 ? -mood * 12 : 0
            let c = CGPoint(x: W * fx, y: H * 0.86 - bounce)
            var banana = ctx
            banana.translateBy(x: c.x, y: c.y)
            banana.rotate(by: .degrees(-78 + droop * (i % 2 == 0 ? 1 : -1)))
            banana.translateBy(x: -26, y: -13)      // Crescent draws from its rect's corner, not its center
            let rect = CGRect(x: 0, y: 0, width: 52, height: 26)
            banana.fill(Crescent().path(in: rect), with: .color(mix((0.78, 0.68, 0.3), (1.0, 0.86, 0.28), p)))
            banana.stroke(Crescent().path(in: rect), with: .color(brown), lineWidth: 2)
            face(&ctx, CGPoint(x: c.x + 4, y: c.y + 1), scale: 0.7, mood: mood, color: brown)
            if tier == 6 {
                var hat = Path()
                hat.move(to: CGPoint(x: c.x - 6, y: c.y - 22)); hat.addLine(to: CGPoint(x: c.x + 2, y: c.y - 40)); hat.addLine(to: CGPoint(x: c.x + 8, y: c.y - 21))
                hat.closeSubpath()
                ctx.fill(hat, with: .color([Color.pink, .purple, .orange, .blue][i]))
            }
            if tier == 0 {
                let ph = (t * 0.8 + Double(i) * 0.3).truncatingRemainder(dividingBy: 1)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 1, y: c.y + 2 + ph * 10, width: 3, height: 4)),
                         with: .color(Color(red: 0.55, green: 0.8, blue: 1.0).opacity(1 - ph)))
            }
        }
    }

    /// Two eyes and a mouth that curves up for a positive mood and down for a negative one.
    private func face(_ ctx: inout GraphicsContext, _ c: CGPoint, scale s: Double, mood: Double, color: Color) {
        for dx in [-5.0, 5.0] {
            ctx.fill(Path(ellipseIn: CGRect(x: c.x + dx * s - 1.8 * s, y: c.y - 5 * s, width: 3.6 * s, height: 3.6 * s)), with: .color(color))
        }
        var mouth = Path()
        mouth.move(to: CGPoint(x: c.x - 6 * s, y: c.y + 5 * s))
        mouth.addQuadCurve(to: CGPoint(x: c.x + 6 * s, y: c.y + 5 * s), control: CGPoint(x: c.x, y: c.y + 5 * s + mood * 8 * s))
        ctx.stroke(mouth, with: .color(color), style: StrokeStyle(lineWidth: max(1.5, 2.2 * s), lineCap: .round))
    }

    private func cloud(_ ctx: inout GraphicsContext, _ c: CGPoint, _ color: Color) {
        var p = Path()
        p.addEllipse(in: CGRect(x: c.x - 30, y: c.y - 6, width: 28, height: 22))
        p.addEllipse(in: CGRect(x: c.x - 14, y: c.y - 16, width: 32, height: 30))
        p.addEllipse(in: CGRect(x: c.x + 6, y: c.y - 6, width: 26, height: 22))
        p.addRoundedRect(in: CGRect(x: c.x - 30, y: c.y + 2, width: 62, height: 14), cornerSize: CGSize(width: 7, height: 7))
        ctx.fill(p, with: .color(color))
    }

    private func star(_ ctx: inout GraphicsContext, _ c: CGPoint, _ r: Double, _ color: Color) {
        var p = Path()
        for k in 0..<8 {
            let a = Double(k) * .pi / 4, rr = k % 2 == 0 ? r : r * 0.35
            let pt = CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)
            if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        ctx.fill(p, with: .color(color))
    }
}

/// The book icon on Budget, shown once the trip has a story. Watches the trip's closed weeks, so it appears as soon as
/// a week closes here or a friend's close arrives.
struct SagaBookButton: View {
    let trip: Trip
    let action: () -> Void
    @Query private var closes: [ExpenseEvent]

    init(trip: Trip, action: @escaping () -> Void) {
        self.trip = trip
        self.action = action
        let id = trip.id.uuidString
        _closes = Query(filter: #Predicate<ExpenseEvent> { $0.scope == id && $0.entityKind == "weekClose" })
    }

    var body: some View {
        let _ = closes.count        // re-checks whenever a week closes or reopens
        if !Saga.entries(for: trip).isEmpty {
            Button(action: action) { Image(systemName: "book.closed.fill") }
                .accessibilityLabel(Saga.book.seriesTitle(Lang.current))
        }
    }
}

/// A trip's town and every story told on it, newest first, to reread any time. The same for everyone on the trip.
struct SagaLibrary: View {
    let trip: Trip
    @Environment(\.dismiss) private var dismiss
    @AppStorage("language") private var language = AppLanguage.es.rawValue

    var body: some View {
        let entries = Saga.entries(for: trip), lang = Lang.current
        let health = Saga.health(entries), tier = Saga.book.tiers[Saga.tier(health)]
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        BunchvilleView(health: health)
                        Text(tier.name(lang)).font(.headline)
                        Text(tier.caption(lang)).font(.subheadline).foregroundStyle(.secondary)
                        Text(tr("Good weeks: %lld · Over budget: %lld", entries.filter { $0.outcome == .good }.count,
                                entries.filter { $0.outcome == .over }.count))
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(Theme.card)
                }
                Section {
                    ForEach(entries.reversed()) { e in
                        NavigationLink { SagaReader(entry: e) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: e.outcome == .good ? "sun.max.fill" : "cloud.rain.fill")
                                    .font(.subheadline).frame(width: 32, height: 32)
                                    .background(Circle().fill(e.outcome == .good ? Theme.yellow : Color(red: 0.55, green: 0.6, blue: 0.72)))
                                    .foregroundStyle(e.outcome == .good ? Color(red: 0.6, green: 0.35, blue: 0.0) : .white)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Saga.title(e)(lang))
                                    Text(([e.number > 0 ? String(format: tr("Chapter %lld of %lld"), e.number, Saga.chapterCount) : nil,
                                           tr(e.outcome == .good ? "Good week" : "Over budget"), range(e.from, e.to)] as [String?])
                                        .compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .listRowBackground(Theme.card)
                    }
                } header: {
                    Text(trip.name)
                } footer: {
                    Text("A new story each time a week closes on this trip, the same for everyone on it. Weeks under budget and weeks over budget each have their own ten chapters, and how the town is doing shapes every one. A new trip starts a new adventure.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(Saga.book.seriesTitle(lang))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
}

/// A story on its own page, with the option to read it in the other language.
struct SagaReader: View {
    let entry: SagaEntry
    @State private var lang = Lang.current

    var body: some View {
        ZStack {
            Color(red: 0.07, green: 0.09, blue: 0.15).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    TranslateButton(lang: $lang)
                    StoryText(entry: entry, lang: lang)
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

/// The weeks that were closed over budget on a shared trip.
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
                            Text(range(r.snap.from, r.snap.to)).font(.subheadline.weight(.semibold))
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
