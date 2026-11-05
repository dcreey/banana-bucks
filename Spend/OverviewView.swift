import SwiftUI
import SwiftData
import Charts

struct CategoryTotal: Identifiable {
    let name: String
    let total: Double
    var id: String { name }
}

enum ReportScope: String, CaseIterable, Identifiable {
    case month = "Month", week = "Week", trip = "Trip"
    var id: String { rawValue }
}

/// Ring of category shares with the total in the middle.
struct CategoryDonut: View {
    let rows: [CategoryTotal]
    private var total: Double { rows.reduce(0) { $0 + $1.total } }

    var body: some View {
        Chart(rows) { r in
            SectorMark(angle: .value("USD", r.total), innerRadius: .ratio(0.64), angularInset: 1.5)
                .cornerRadius(4)
                .foregroundStyle(Categories.info(r.name).color)
        }
        .frame(height: 200)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
        .chartLegend(.hidden)
        .overlay {
            VStack(spacing: 2) {
                Text("Total").font(.caption).foregroundStyle(.secondary)
                Text(usd(total)).font(.title.weight(.semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.5).frame(width: 130)
            }
        }
    }
}

/// Categories ranked by amount, each with its share and a bar relative to the largest.
struct RankedList: View {
    let rows: [CategoryTotal]
    private var total: Double { rows.reduce(0) { $0 + $1.total } }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                let c = Categories.info(r.name)
                VStack(spacing: 6) {
                    HStack(spacing: 12) {
                        Image(systemName: c.symbol).foregroundStyle(c.color).frame(width: 24)
                        Text(c.title)
                        Spacer()
                        Text("\(total > 0 ? Int((r.total / total * 100).rounded()) : 0)%").foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                        Text(usd(r.total)).monospacedDigit().lineLimit(1).fixedSize().frame(minWidth: 80, alignment: .trailing)
                    }
                    GeometryReader { g in
                        Capsule().fill(c.color.opacity(0.85))
                            .frame(width: g.size.width * (max(rows.first?.total ?? 0, 0) > 0 ? max(r.total, 0) / rows[0].total : 0), height: 4)
                    }
                    .frame(height: 4)
                }
                .padding(.vertical, 10).padding(.horizontal, 14)
                if i < rows.count - 1 { Divider().padding(.leading, 50) }
            }
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
    }
}

extension Date {
    /// The Monday on or before this date.
    var weekStart: Date {
        var cal = Calendar.current
        cal.firstWeekday = 2
        return cal.dateInterval(of: .weekOfYear, for: self)?.start ?? self
    }
    func addingWeeks(_ n: Int) -> Date { Calendar.current.date(byAdding: .weekOfYear, value: n, to: self) ?? self }
}
