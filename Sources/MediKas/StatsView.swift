import SwiftUI
import Charts

struct StatsView: View {
    @EnvironmentObject var store: Store
    @Local private var year: Int? = Date().year
    @Local private var grouping: Grouping = .maand
    @Local private var basis: DateBasis = .werkdatum
    @Local private var metric: ChartMetric = .omzet
    @Local private var showDetails = true
    @Local private var source: IncomeSource = .alles

    private var scopeYear: Int? { grouping == .jaar ? nil : year }
    private var all: [Invoice] { store.statsInvoices }
    private var sent: [Invoice] { all.filter { source.includes($0.billTo.kind) } }
    /// Kosten tellen alleen mee bij ‘Alles’ (ze horen niet bij één bron).
    private var expenses: [Expense] { source == .alles ? store.data.expenses : [] }
    private var hasSpoedposten: Bool {
        store.data.clients.contains { $0.kind == .spoedpost } || all.contains { $0.billTo.kind == .spoedpost }
    }

    var body: some View {
        let rows = Analytics.periods(sent, expenses: expenses, grouping: grouping, basis: basis, year: scopeYear)
        let previous = scopeYear.map { Analytics.periods(sent, grouping: grouping, basis: basis, year: $0 - 1) }
        let clients = Analytics.clients(sent, basis: basis, year: scopeYear)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader("Statistieken", subtitle: scopeYear.map { "Per \(grouping.rawValue.lowercased()) in \(String($0)) · op \(basis.rawValue.lowercased())" }
                           ?? "Alle jaren · op \(basis.rawValue.lowercased())") {
                    if grouping != .jaar { YearPicker(year: $year, allowAll: false) }
                    Picker("Op basis van", selection: $basis) {
                        ForEach(DateBasis.allCases) { Text("Op \($0.rawValue.lowercased())").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .help("Werkdatum: wanneer je werkte. Factuurdatum: wanneer gefactureerd (relevant voor je boekhouding/aangifte).")
                    Button { exportCSV(rows) } label: { Label("Exporteer", systemImage: "square.and.arrow.up") }
                        .help("Exporteer deze cijfers als CSV (Excel/Numbers)")
                }
                .padding(.bottom, 8)

                if !all.isEmpty && (hasSpoedposten || source != .alles) {
                    HStack(spacing: 10) {
                        Text("Inkomsten uit").font(.callout).foregroundStyle(.secondary)
                        ChipPicker(options: IncomeSource.allCases, selection: $source) { $0.rawValue }
                        Spacer()
                        if source != .alles {
                            Text("Kosten en target tellen alleen bij ‘Alles’").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                if !all.isEmpty && sent.isEmpty {
                    EmptyState(icon: source == .spoedposten ? "light.beacon.max" : "cross.case",
                               title: "Nog geen facturen van \(source.rawValue.lowercased())",
                               message: source == .spoedposten
                                ? "Voeg je spoedposten toe onder Relaties → Spoedposten en importeer de facturen die je al hebt verstuurd."
                                : "Er zijn nog geen verstuurde facturen aan praktijken.",
                               primary: ("Toon alles", { source = .alles }),
                               secondary: source == .spoedposten ? ("Naar spoedposten", { store.sidebar = .spoedposten }) : nil)
                        .card()
                } else if sent.isEmpty {
                    EmptyState(icon: "chart.bar.xaxis", title: "Nog geen cijfers",
                               message: "Zodra je een factuur verstuurt, zie je hier je omzet, uren, kilometers en betaalgedrag per maand, kwartaal of jaar. Concepten tellen niet mee.",
                               primary: ("Naar facturen", { store.sidebar = .facturen }))
                        .card()
                } else if rows.allSatisfy({ $0.invoiced == 0 && $0.received == 0 && $0.hours == 0 }), let y = scopeYear {
                    EmptyState(icon: "calendar", title: "Geen cijfers in \(String(y))",
                               message: "In \(String(y)) zijn er (op \(basis.rawValue.lowercased())) nog geen verstuurde facturen of betalingen.",
                               primary: ("Toon per jaar", { grouping = .jaar }),
                               secondary: ("Huidig jaar", { year = Date().year }))
                        .card()
                } else {
                // Rij 1: kerncijfers + grafiek
                HStack(alignment: .top, spacing: 16) {
                    tiles(rows, previous: previous).frame(maxWidth: .infinity)
                    PeriodChartCard(title: "Verloop", icon: "chart.bar",
                                    rows: { _ in rows }, highlightKey: PeriodKey.of(Date(), grouping), metric: $metric,
                                    metrics: source == .alles ? [.omzet, .ontvangen, .kosten, .uren, .km] : ChartMetric.income,
                                    target: source == .alles ? targetForPeriod : nil) {
                        Menu {
                            Picker("Groeperen", selection: $grouping) {
                                ForEach(Grouping.allCases) { Text("Per \($0.rawValue.lowercased())").tag($0) }
                            }
                            .pickerStyle(.inline)
                        } label: {
                            Text("Per \(grouping.rawValue.lowercased())")
                        }
                        .menuStyle(.button)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                }
                .fixedSize(horizontal: false, vertical: true)

                // Rij 2: target + verdeling praktijken/spoedposten
                if source == .alles {
                    HStack(alignment: .top, spacing: 16) {
                        if let y = scopeYear { TargetCard(year: y, basis: basis).frame(maxWidth: .infinity) }
                        if hasSpoedposten { SourcesCard(rows: rows, grouping: grouping, source: $source).frame(maxWidth: .infinity) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }

                // Rij 2b: kosten en resultaat
                if source == .alles && !store.data.expenses.isEmpty {
                    costsCard(rows)
                }

                // Rij 3: praktijken (breed) + km en betaalgedrag (smal, gestapeld)
                HStack(alignment: .top, spacing: 16) {
                    clientsCard(clients).frame(maxWidth: .infinity)
                    VStack(spacing: 16) {
                        kmCard(rows)
                        paymentCard
                    }
                    .frame(width: 320)
                }
                .fixedSize(horizontal: false, vertical: true)

                // Rij 3: alle cijfers
                detailsCard(rows)

                Text("Concepten tellen niet mee. ‘\(basis.rawValue)’ bepaalt in welke periode uren, km en omzet vallen; ontvangsten tellen op de betaaldatum.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 28).padding(.bottom, 28).padding(.top, 6)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .canvas()
        .navigationTitle("Statistieken")
        .onChange(of: grouping) { _, g in if g != .jaar && year == nil { year = Date().year } }
        .onChange(of: source) { _, s in if s != .alles && metric == .kosten { metric = .omzet } }
    }

    // MARK: Tegels

    private func tiles(_ rows: [PeriodRow], previous: [PeriodRow]?) -> some View {
        let invoiced = rows.sum(\.invoiced)
        let received = rows.sum(\.received)
        let hours = rows.sum(\.hours)
        let days = rows.reduce(0) { $0 + $1.days }
        let prevInvoiced = previous?.sum(\.invoiced) ?? 0

        var change: (String, Color)? = nil
        if let year = scopeYear, prevInvoiced > 0 {
            let pct = ((invoiced - prevInvoiced) / prevInvoiced * 100).double
            change = ("\(pct >= 0 ? "+" : "−")\(Decimal(abs(pct)).fmt(0))% vs \(String(year - 1))", pct >= 0 ? .green : .orange)
        }
        let receivedPct = invoiced > 0 ? Int((received / invoiced * 100).double.rounded()) : 0

        return VStack(spacing: 16) {
            HStack(spacing: 16) {
                MetricTile(icon: "doc.text", value: invoiced.euro, label: "Gefactureerd",
                           status: change?.0, statusColor: change?.1 ?? .secondary)
                MetricTile(icon: "arrow.down.circle", value: received.euro, label: "Ontvangen:",
                           status: invoiced > 0 ? "\(receivedPct)%" : "—", statusColor: receivedPct >= 90 ? .green : accent)
            }
            HStack(spacing: 16) {
                MetricTile(icon: "clock", value: hours.fmt(1), label: "Uren ·",
                           status: "\(days) werkdagen", statusColor: .secondary)
                MetricTile(icon: "eurosign.circle", value: hours > 0 ? (invoiced / hours).rounded().euro : "—",
                           label: "Per uur", status: "incl. km", statusColor: .secondary)
            }
        }
    }

    // MARK: Praktijken

    private func clientsCard(_ clients: [ClientRow]) -> some View {
        let total = clients.sum(\.invoiced)
        return VStack(alignment: .leading, spacing: 14) {
            CardHeader(icon: "cross.case", title: source == .spoedposten ? "Spoedposten" : (hasSpoedposten && source == .alles ? "Opdrachtgevers" : "Praktijken"),
                       subtitle: "\(clients.count) met omzet in deze periode")
            if clients.isEmpty {
                Text("Nog geen verstuurde facturen in deze periode.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120)
            }
            ForEach(clients) { c in
                HStack(spacing: 12) {
                    Initials(name: c.name)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(c.name).fontWeight(.medium).lineLimit(1)
                            if hasSpoedposten && source == .alles {
                                HStack(spacing: 4) {
                                    Circle().fill(c.kind.chartColor).frame(width: 7, height: 7)
                                    Text(c.kind.label)
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(c.invoiced.euro).monospacedDigit().fontWeight(.medium)
                        }
                        CapsuleBar(fraction: total > 0 ? (c.invoiced / total).double : 0, height: 6)
                        HStack {
                            Text("\(c.hours.fmt(1)) uur · \(c.km.fmt(0)) km · \(c.invoices) factu\(c.invoices == 1 ? "ur" : "ren")")
                            Spacer()
                            if c.outstanding > 0 {
                                Text("\(c.outstanding.euro) open").foregroundStyle(accent)
                            } else {
                                Text(total > 0 ? "\(Int(((c.invoiced / total) * 100).double.rounded()))%" : "")
                            }
                        }
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .padding(.vertical, 2)
            }
            Spacer(minLength: 0)
        }
        .card()
    }

    // MARK: Target in de grafiek

    /// Target per periode in de grafiek: maand, kwartaal of jaar.
    private func targetForPeriod(_ r: PeriodRow) -> Double? {
        guard let t = store.target(for: r.key.year) else { return nil }
        switch grouping {
        case .maand: return t.month(r.key.index).double
        case .kwartaal: return t.quarter(r.key.index).double
        case .jaar: return t.amount.double
        }
    }

    // MARK: Kosten en resultaat

    private func costsCard(_ rows: [PeriodRow]) -> some View {
        let invoiced = rows.sum(\.invoiced)
        let costs = rows.sum(\.expenses)
        let result = invoiced - costs
        let scoped = store.data.expenses.filter { scopeYear == nil || $0.date.year == scopeYear }
        let byCategory = ExpenseCategory.allCases
            .map { c in (c, scoped.filter { $0.category == c }.sum(\.amount)) }
            .filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        return VStack(alignment: .leading, spacing: 14) {
            CardHeader(icon: "cart", title: "Kosten en resultaat", subtitle: "Gefactureerd min aankoopfacturen (incl. btw)") {
                Button("Naar uitgaven") { store.sidebar = .uitgaven }.buttonStyle(.link)
            }
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    costLine("Gefactureerd", invoiced, bold: false)
                    costLine("Kosten", costs, bold: false, minus: true)
                    Divider()
                    costLine("Resultaat", result, bold: true, color: result < 0 ? .orange : .primary)
                    Text(invoiced > 0 ? "Kosten zijn \(Int((costs / invoiced * 100).double.rounded()))% van de omzet" : " ")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(width: 280)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(byCategory.prefix(5), id: \.0) { c, amount in
                        HStack(spacing: 10) {
                            Label(c.rawValue, systemImage: c.icon).lineLimit(1).frame(width: 230, alignment: .leading)
                            CapsuleBar(fraction: costs > 0 ? (amount / costs).double : 0, height: 6)
                            Text(amount.euro).monospacedDigit().frame(width: 100, alignment: .trailing)
                        }
                        .font(.callout)
                    }
                    if byCategory.count > 5 {
                        Text("+ \(byCategory.count - 5) andere categorieën").font(.caption).foregroundStyle(.secondary)
                    }
                    if byCategory.isEmpty {
                        Text("Geen aankoopfacturen in deze periode.").foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .card()
    }

    private func costLine(_ label: String, _ value: Decimal, bold: Bool, color: Color = .primary, minus: Bool = false) -> some View {
        HStack {
            Text(label).foregroundStyle(bold ? .primary : .secondary)
            Spacer()
            Text((minus ? "− " : "") + value.rounded().euro).monospacedDigit().foregroundStyle(color)
        }
        .font(bold ? .title3.weight(.semibold) : .body)
    }

    // MARK: Kilometers

    private func kmCard(_ rows: [PeriodRow]) -> some View {
        let commute = rows.sum(\.commuteKm).double
        let visits = rows.sum(\.visitKm).double
        let total = commute + visits
        return VStack(alignment: .leading, spacing: 12) {
            CardHeader(icon: "car", title: "Kilometers")
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Decimal(total).fmt(0)).font(.system(size: 30, weight: .semibold, design: .rounded)).tracking(-0.6).monospacedDigit()
                Text("km").foregroundStyle(.secondary)
                Spacer()
                Text(rows.sum(\.kmAmount).rounded().euro).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            GeometryReader { geo in
                HStack(spacing: 3) {
                    Capsule().fill(accent).frame(width: total > 0 ? max(6, (geo.size.width - 3) * commute / total) : geo.size.width / 2)
                    Capsule().fill(accent.opacity(0.3))
                }
            }
            .frame(height: 8)
            HStack {
                legend(accent, "Woon-werk", Decimal(commute).fmt(0))
                Spacer()
                legend(accent.opacity(0.3), "Visites", Decimal(visits).fmt(0))
            }
            .font(.caption)
        }
        .card()
    }

    private func legend(_ color: Color, _ label: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
    }

    // MARK: Betaalgedrag

    private var paymentCard: some View {
        let inScope = sent.filter { scopeYear == nil || $0.date.year == scopeYear }
        let paid = inScope.filter { $0.status() == .paid }
        let days = paid.compactMap { inv in inv.lastPaymentDate.map { nlCalendar.dateComponents([.day], from: inv.date, to: $0).day ?? 0 } }
        let avg = days.isEmpty ? nil : Double(days.reduce(0, +)) / Double(days.count)
        let onTime = paid.filter { ($0.lastPaymentDate ?? .distantFuture) <= $0.dueDate.adding(days: 1) }.count
        return VStack(alignment: .leading, spacing: 12) {
            CardHeader(icon: "hourglass", title: "Betaalgedrag")
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(avg.map { Decimal($0).fmt(0) } ?? "—")
                    .font(.system(size: 30, weight: .semibold, design: .rounded)).tracking(-0.6).monospacedDigit()
                Text("dagen gemiddeld").foregroundStyle(.secondary)
            }
            CapsuleBar(fraction: paid.isEmpty ? 0 : Double(onTime) / Double(paid.count), color: .green, height: 8)
            HStack {
                Text(paid.isEmpty ? "Nog geen betaalde facturen" : "\(onTime) van \(paid.count) op tijd betaald")
                Spacer()
                Text("termijn \(store.data.settings.paymentTermDays) d")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }

    // MARK: Alle cijfers

    private func detailsCard(_ rows: [PeriodRow]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(icon: "tablecells", title: "Alle cijfers", subtitle: "Per \(grouping.rawValue.lowercased())") {
                Button(showDetails ? "Verberg" : "Toon") {
                    withAnimation(.spring(response: 0.35, dampingFraction: 1)) { showDetails.toggle() }
                }
                .buttonStyle(.link)
            }
            if showDetails { periodTable(rows).transition(.opacity) }
        }
        .card()
    }

    /// Echte tabel (macOS): kolomkoppen, afwisselende rijen, rechts uitgelijnde getallen, totaalregel.
    private func periodTable(_ rows: [PeriodRow]) -> some View {
        var total = PeriodRow(key: PeriodKey(year: 9999, index: 99))
        total.label = "Totaal"
        for r in rows {
            total.hours += r.hours; total.commuteKm += r.commuteKm; total.visitKm += r.visitKm
            total.hoursAmount += r.hoursAmount; total.kmAmount += r.kmAmount; total.received += r.received
            total.expenses += r.expenses
            total.workDays.formUnion(r.workDays)
        }
        let all = rows + [total]
        func isTotal(_ r: PeriodRow) -> Bool { r.key == total.key }
        func cell(_ text: String, _ r: PeriodRow, color: Color = .primary) -> some View {
            Text(text)
                .monospacedDigit()
                .fontWeight(isTotal(r) ? .semibold : .regular)
                .foregroundStyle(r.invoiced == 0 && r.received == 0 && !isTotal(r) ? .secondary : color)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        return Table(all) {
            TableColumn("Periode") { r in
                Text(r.label).fontWeight(isTotal(r) ? .semibold : .regular)
                    .foregroundStyle(r.invoiced == 0 && r.received == 0 && !isTotal(r) ? .secondary : .primary)
            }
            .width(95)
            TableColumn("Werkdagen") { r in cell("\(r.days)", r) }.width(72).alignment(.numeric)
            TableColumn("Uren") { r in cell(r.hours.fmt(), r) }.width(58).alignment(.numeric)
            TableColumn("Km") { r in cell(r.km.fmt(0), r).help("Woon-werk \(r.commuteKm.fmt(0)) · visites \(r.visitKm.fmt(0))") }.width(70).alignment(.numeric)
            Group {
            TableColumn("Werkzaamheden") { r in cell(r.hoursAmount.euro, r) }.width(108).alignment(.numeric)
            TableColumn("Reiskosten") { r in cell(r.kmAmount.rounded().euro, r) }.width(88).alignment(.numeric)
            TableColumn("Gefactureerd") { r in cell(r.invoiced.euro, r) }.width(110).alignment(.numeric)
            TableColumn("Ontvangen") { r in cell(r.received.euro, r) }.width(105).alignment(.numeric)
            TableColumn("Kosten") { r in cell(source == .alles ? r.expenses.euro : "—", r) }.width(95).alignment(.numeric)
            TableColumn("Resultaat") { r in
                cell(source == .alles ? r.result.rounded().euro : "—", r, color: r.result < 0 ? .orange : .primary)
            }
            .width(108).alignment(.numeric)
            }
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .background(TableGridLines().frame(width: 0, height: 0))   // scheidingslijnen tussen de rijen
        .scrollDisabled(true)
        .scrollContentBackground(.hidden)
        .frame(height: CGFloat(all.count) * 24 + 34)
        .accessibilityLabel("Alle cijfers per \(grouping.rawValue.lowercased())")
    }

    private func exportCSV(_ rows: [PeriodRow]) {
        let text = CSV.make(["Periode", "Werkdagen", "Uren", "Woon-werk km", "Visite km", "Bedrag uren", "Km-vergoeding", "Gefactureerd",
                             "Waarvan praktijken", "Waarvan spoedposten", "Ontvangen", "Kosten", "Resultaat"],
                            rows.map { [$0.label, "\($0.days)", CSV.num($0.hours), CSV.num($0.commuteKm), CSV.num($0.visitKm),
                                        CSV.num($0.hoursAmount), CSV.num($0.kmAmount.rounded()), CSV.num($0.invoiced),
                                        CSV.num($0.practiceAmount.rounded()), CSV.num($0.spoedpostAmount.rounded()), CSV.num($0.received),
                                        CSV.num($0.expenses), CSV.num($0.result.rounded())] })
        let scope = (scopeYear.map(String.init) ?? "alle jaren") + (source == .alles ? "" : " \(source.rawValue.lowercased())")
        CSV.save(text, name: "Statistieken per \(grouping.rawValue.lowercased()) \(scope) (\(basis.rawValue.lowercased())).csv")
    }
}


// MARK: - Praktijken en spoedposten

/// Verdeling van de omzet over praktijken en spoedposten, met een gestapelde grafiek per periode.
struct SourcesCard: View {
    let rows: [PeriodRow]
    let grouping: Grouping
    @Binding var source: IncomeSource
    @Local private var hovered: String?

    init(rows: [PeriodRow], grouping: Grouping, source: Binding<IncomeSource>) {
        self.rows = rows; self.grouping = grouping; _source = source
    }

    private struct Part: Identifiable {
        let row: PeriodRow
        let kind: ClientKind
        var id: String { row.shortLabel + kind.rawValue }
        var amount: Double { (kind == .praktijk ? row.practiceAmount : row.spoedpostAmount).double }
    }

    var body: some View {
        let practice = rows.sum(\.practiceAmount).rounded()
        let spoed = rows.sum(\.spoedpostAmount).rounded()
        let total = practice + spoed
        let hoveredRow = rows.first { $0.shortLabel == hovered }
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(icon: "chart.bar.doc.horizontal", title: "Praktijken en spoedposten",
                       subtitle: hoveredRow.map { $0.label } ?? "Gefactureerd per bron · klik om te filteren")
            HStack(spacing: 12) {
                legendButton(.praktijk, hoveredRow.map { $0.practiceAmount.rounded() } ?? practice,
                             of: hoveredRow.map { $0.invoiced } ?? total)
                legendButton(.spoedpost, hoveredRow.map { $0.spoedpostAmount.rounded() } ?? spoed,
                             of: hoveredRow.map { $0.invoiced } ?? total)
            }
            Chart(rows.flatMap { r in ClientKind.allCases.map { Part(row: r, kind: $0) } }) { p in
                BarMark(x: .value("Periode", p.row.shortLabel), y: .value("Gefactureerd", p.amount), width: .ratio(0.58))
                    .foregroundStyle(by: .value("Bron", p.kind.plural))
                    .cornerRadius(3)
                    .opacity(hovered == nil || hovered == p.row.shortLabel ? 1 : 0.45)
                    .accessibilityLabel("\(p.row.label), \(p.kind.plural)")
                    .accessibilityValue(Decimal(p.amount).rounded(0).euro)
            }
            .chartForegroundStyleScale([ClientKind.praktijk.plural: ClientKind.praktijk.chartColor,
                                        ClientKind.spoedpost.plural: ClientKind.spoedpost.chartColor])
            .chartLegend(.hidden)   // de knoppen hierboven zijn de legenda
            .chartXSelection(value: $hovered)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3])).foregroundStyle(Color.secondary.opacity(0.35))
                    AxisValueLabel { if let d = v.as(Double.self) { Text(ChartMetric.omzet.axis(d)) } }
                }
            }
            .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.caption) } }
            .frame(minHeight: 150)
        }
        .card()
    }

    private func legendButton(_ kind: ClientKind, _ amount: Decimal, of total: Decimal) -> some View {
        let target: IncomeSource = kind == .praktijk ? .praktijken : .spoedposten
        return Button { source = target } label: {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 3).fill(kind.chartColor).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text(kind.plural).font(.caption).foregroundStyle(.secondary)
                    Text(amount.euro).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 4)
                Text(total > 0 ? "\(Int((amount / total * 100).double.rounded()))%" : "—")
                    .font(.callout.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(10)
            .background(Color.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Toon alleen \(kind.plural.lowercased())")
        .accessibilityLabel("\(kind.plural), \(amount.euro)")
        .accessibilityHint("Filtert de statistieken op \(kind.plural.lowercased())")
    }
}
