import SwiftUI
import SwiftData
import Charts

struct CategoryTotal: Identifiable {
    let name: String
    let total: Double
    var id: String { name }
}

struct OverviewView: View {
    @Query private var allocations: [Allocation]
    @State private var month = Date().monthStart
    @State private var showAdd = false

    /// Reports read allocations (not transaction dates), so a spread expense lands in each month it covers.
    private var rows: [CategoryTotal] {
        let inMonth = allocations.filter {
            Calendar.current.isDate($0.monthStart, equalTo: month, toGranularity: .month)
        }
        return Dictionary(grouping: inMonth) { $0.expense?.category ?? "Other" }
            .map { CategoryTotal(name: $0.key, total: $0.value.reduce(0) { $0 + $1.usd }) }
            .sorted { $0.total > $1.total }
    }
    private var total: Double { rows.reduce(0) { $0 + $1.total } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    monthSwitcher
                    if rows.isEmpty {
                        ContentUnavailableView("Nothing spent", systemImage: "leaf",
                                               description: Text("No expenses in this month."))
                            .padding(.top, 40)
                    } else {
                        donut
                        ranked
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Overview")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add expense")
                }
            }
            .sheet(isPresented: $showAdd) { EntryView() }
        }
    }

    private var monthSwitcher: some View {
        HStack {
            Button { month = month.addingMonths(-1) } label: { Image(systemName: "chevron.left") }
            Spacer()
            Button { month = Date().monthStart } label: {
                Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
            }
            .buttonStyle(.plain)
            Spacer()
            Button { month = month.addingMonths(1) } label: { Image(systemName: "chevron.right") }
        }
        .padding(.horizontal, 8)
    }

    private var donut: some View {
        Chart(rows) { r in
            SectorMark(angle: .value("USD", r.total), innerRadius: .ratio(0.64), angularInset: 1.5)
                .cornerRadius(4)
                .foregroundStyle(Categories.info(r.name).color)
        }
        .frame(height: 230)
        .chartLegend(.hidden)
        .overlay {
            VStack(spacing: 2) {
                Text("Total").font(.caption).foregroundStyle(.secondary)
                Text(usd(total)).font(.title.weight(.semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.5).frame(width: 130)
            }
        }
    }

    private var ranked: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                let c = Categories.info(r.name)
                VStack(spacing: 6) {
                    HStack(spacing: 12) {
                        Image(systemName: c.symbol).foregroundStyle(c.color).frame(width: 24)
                        Text(r.name)
                        Spacer()
                        Text("\(Int((r.total / total * 100).rounded()))%").foregroundStyle(.secondary)
                        Text(usd(r.total)).monospacedDigit().lineLimit(1).fixedSize().frame(minWidth: 80, alignment: .trailing)
                    }
                    GeometryReader { g in
                        Capsule().fill(c.color.opacity(0.85))
                            .frame(width: g.size.width * r.total / (rows.first?.total ?? 1), height: 4)
                    }
                    .frame(height: 4)
                }
                .padding(.vertical, 10).padding(.horizontal, 14)
                if i < rows.count - 1 { Divider().padding(.leading, 50) }
            }
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemGroupedBackground)))
    }
}
