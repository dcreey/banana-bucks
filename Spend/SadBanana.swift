import SwiftUI

/// What the user sees after closing a week over budget: a very sad banana under a rain cloud, and a short fable about
/// what happens when there is no money left for bananas.
struct Parable {
    let title: String
    let story: String
    let moral: String

    /// Ten stories. The text is the English the translations are keyed on.
    static let all: [Parable] = [
        Parable(title: "The Ant and the Brunch",
                story: "All summer the ant ordered the $19 avocado toast \"for morale\" while the grasshopper quietly bought bananas in bulk. Winter came. The grasshopper had a pantry. The ant had a very nice photo of toast.",
                moral: "Toast is not a pension."),
        Parable(title: "The Boy Who Cried Sale",
                story: "A man told the whole village he had saved $40 because the shoes were 20% off. The village believed him, until his bank balance showed up in person, wearing a name tag that said REALITY. He had spent $160 on shoes. There were no bananas that winter, only coupons.",
                moral: "You didn't save $40. You spent $160."),
        Parable(title: "The Emperor's New Subscriptions",
                story: "An emperor paid for fourteen streaming services and watched none of them. His advisers said only the wise could see the shows. When the treasurer finally checked, the throne room was empty and the only thing on every screen was a buffering banana.",
                moral: "Cancel something. Anything."),
        Parable(title: "The Three Little Pigs and the Rent",
                story: "The first pig built with straw, the second with sticks, and the third spent his brick money on bananas for everyone at the bar. The wolf huffed, puffed, and politely asked for the first month's rent. No house fell down. They just all had to move in with their mother.",
                moral: "Generosity is lovely. Landlords are patient only until the 1st."),
        Parable(title: "Goldilocks and the Just-Right Budget",
                story: "Goldilocks tried three budgets: too tight, too loose, and one that was apparently just right. She blew through it by Tuesday. The three bears came home to find her weeping into an empty bowl where the bananas used to be.",
                moral: "\"Just right\" expires on Sunday."),
        Parable(title: "The Little Mermaid's Exchange Rate",
                story: "She traded her voice for legs, then her legs for a long weekend in Tulum. Now she has neither, and the sea witch sends invoices by conch shell. The only banana she sees these days is the one on the label of someone else's smoothie.",
                moral: "Nobody ever read the terms. Not even underwater."),
        Parable(title: "Rapunzel's Delivery Fees",
                story: "Rapunzel let down her hair only for deliveries. By Friday the tower had forty-seven tipped drivers, a tip jar full of regret, and a prince at the window asking for just one banana. She had only receipts.",
                moral: "Never let your hair down for a $9 delivery fee."),
        Parable(title: "Jack and the Beanstalk, Out of Beans",
                story: "Jack sold the cow for magic beans, then spent the beans on a vacation, then spent the vacation on a second vacation. At the top of the beanstalk lives a giant who only accepts Venmo. Jack still owes him for a banana.",
                moral: "The giant always gets paid."),
        Parable(title: "The Golden Banana",
                story: "A king spent a whole week of gold on a banana made of solid gold. It was magnificent and one hundred percent inedible. The monkeys laughed from the trees, and the king went to bed hungry beside the most expensive fruit in the realm.",
                moral: "Some assets cannot be eaten."),
        Parable(title: "Cinderella and the Statement Credit",
                story: "At midnight the carriage turned back into a pumpkin, the gown back into rags, and the balance stayed exactly as it was. The prince found the glass slipper, and also the receipt for it. Cinderella was last seen negotiating with a monkey for one banana on credit.",
                moral: "The pumpkin comes back. So does the bill."),
    ]

    /// A story other than the last one shown.
    static func next() -> Parable {
        let defaults = UserDefaults.standard
        let last = defaults.object(forKey: "lastSadStory") as? Int ?? -1
        var i = Int.random(in: 0..<all.count)
        if i == last { i = (i + 1) % all.count }
        defaults.set(i, forKey: "lastSadStory")
        return all[i]
    }
}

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

/// The overlay itself: dimmed screen, the banana, how far over, and a story.
struct SadBananaStory: View {
    let over: Double
    let onDone: () -> Void
    @State private var parable = Parable.next()
    @State private var arrived = false

    var body: some View {
        ZStack {
            Color(red: 0.07, green: 0.09, blue: 0.15).opacity(0.95).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    SadBanana().scaleEffect(arrived ? 1 : 0.4).opacity(arrived ? 1 : 0)
                    Text(tr("Over budget by %@", usd(over)))
                        .font(.title2.weight(.bold)).foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.5))
                    Text(tr(parable.title)).font(.headline).foregroundStyle(.white).multilineTextAlignment(.center)
                        .padding(.top, 6)
                    Text(tr(parable.story)).font(.body).foregroundStyle(.white.opacity(0.9)).multilineTextAlignment(.leading)
                    Text(tr(parable.moral)).font(.callout.italic().weight(.semibold)).foregroundStyle(Theme.yellow)
                        .multilineTextAlignment(.center).padding(.top, 4)
                    Button("I'll do better") { onDone() }.buttonStyle(YellowButtonStyle()).padding(.top, 14)
                }
                .padding(.horizontal, 24).padding(.vertical, 40)
                .frame(maxWidth: .infinity)
            }
        }
        .transition(.opacity)
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.55)) { arrived = true } }
    }
}
