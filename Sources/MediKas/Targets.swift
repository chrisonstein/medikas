import SwiftUI

// Omzettargets: één jaartarget, automatisch over de maanden verdeeld. Een maand kun je vastzetten
// (bv. lager door verlof); het verschil wordt dan over de andere maanden verdeeld.

/// Voortgang ten opzichte van het target van één jaar.
struct TargetProgress {
    let target: YearTarget
    /// Gefactureerd per maand (1-12), alle bronnen.
    let actualByMonth: [Int: Decimal]
    let today: Date

    var actual: Decimal { actualByMonth.values.reduce(0, +) }
    var fraction: Double { target.amount > 0 ? (actual / target.amount).double : 0 }
    var isCurrentYear: Bool { today.year == target.year }

    /// Wat je volgens het target tot vandaag gefactureerd zou moeten hebben.
    var expectedToDate: Decimal {
        if today.year > target.year { return target.amount }
        if today.year < target.year { return 0 }
        let m = today.month
        let days = Decimal(nlCalendar.range(of: .day, in: .month, for: today)?.count ?? 30)
        let day = Decimal(nlCalendar.component(.day, from: today))
        let before = m > 1 ? target.toDate(month: m - 1) : 0
        return (before + target.month(m) * day / days).rounded(0)
    }

    var ahead: Decimal { actual - expectedToDate }
    var remaining: Decimal { max(0, target.amount - actual) }
    /// Resterende maanden, inclusief de huidige.
    var monthsLeft: Int { isCurrentYear ? 13 - today.month : (today.year < target.year ? 12 : 0) }
    /// Wat er per resterende maand nodig is om het target te halen.
    var neededPerMonth: Decimal? { monthsLeft > 0 ? (remaining / Decimal(monthsLeft)).rounded(0) : nil }

    @MainActor static func make(store: Store, year: Int, basis: DateBasis, today: Date = Date()) -> TargetProgress? {
        guard let t = store.target(for: year) else { return nil }
        let rows = Analytics.periods(store.statsInvoices, grouping: .maand, basis: basis, year: year)
        return TargetProgress(target: t, actualByMonth: Dictionary(rows.map { ($0.key.index, $0.invoiced) }, uniquingKeysWith: +), today: today)
    }
}

/// Kaart in Statistieken: hoever je bent met het jaartarget.
struct TargetCard: View {
    @EnvironmentObject var store: Store
    let year: Int
    let basis: DateBasis
    @Local private var editing = false

    init(year: Int, basis: DateBasis) { self.year = year; self.basis = basis }

    var body: some View {
        let p = TargetProgress.make(store: store, year: year, basis: basis)
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(icon: "target", title: "Target \(String(year))",
                       subtitle: p == nil ? "Nog geen target ingesteld" : "Gefactureerd, praktijken en spoedposten samen") {
                Button(p == nil ? "Stel in…" : "Aanpassen…") { editing = true }
                    .help("Jaartarget en maandtargets instellen")
            }
            if let p {
                progress(p)
            } else {
                Text("Stel een jaartarget in. MediKas verdeelt het over de maanden; een maand met verlof zet je lager, de rest gaat dan omhoog.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Jaartarget instellen…") { editing = true }.buttonStyle(.borderedProminent)
            }
            Spacer(minLength: 0)
        }
        .card()
        .sheet(isPresented: $editing) { TargetsSheet(year: year) }
    }

    @ViewBuilder private func progress(_ p: TargetProgress) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(p.actual.rounded(0).euro.replacingOccurrences(of: ",00", with: ""))
                .font(.system(size: 30, weight: .semibold, design: .rounded)).tracking(-0.6).monospacedDigit()
            Text("van \(p.target.amount.rounded(0).euro.replacingOccurrences(of: ",00", with: ""))").foregroundStyle(.secondary)
            Spacer()
            Text("\(Int((p.fraction * 100).rounded()))%").font(.title3.weight(.semibold)).monospacedDigit()
        }
        // Balk met een streepje waar je volgens het target nu zou moeten zijn
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                CapsuleBar(fraction: p.fraction, color: p.ahead >= 0 ? .green : accent, height: 10)
                if p.isCurrentYear, p.target.amount > 0 {
                    let x = geo.size.width * min(1, (p.expectedToDate / p.target.amount).double)
                    Rectangle().fill(Color.primary.opacity(0.7)).frame(width: 2, height: 16).offset(x: x - 1)
                        .help("Volgens het target zou je nu op \(p.expectedToDate.euro) staan")
                }
            }
        }
        .frame(height: 16)
        .accessibilityElement()
        .accessibilityLabel("Voortgang target")
        .accessibilityValue("\(Int((p.fraction * 100).rounded())) procent")

        HStack(alignment: .top, spacing: 12) {
            if p.isCurrentYear {
                stat(p.ahead >= 0 ? "Voor op schema" : "Achter op schema", abs(p.ahead).euro,
                     detail: "verwacht nu \(p.expectedToDate.euro)", color: p.ahead >= 0 ? .green : .orange,
                     icon: p.ahead >= 0 ? "arrow.up.right" : "arrow.down.right")
                let m = Date().month
                let monthActual = p.actualByMonth[m] ?? 0
                let monthTarget = p.target.month(m)
                stat("\(Fmt.month.string(from: Date()).capitalized)", monthActual.euro,
                     detail: "target \(monthTarget.euro)\(p.target.monthOverrides[m] != nil ? " (aangepast)" : "")",
                     color: monthActual >= monthTarget ? .green : .secondary, icon: "calendar")
            } else {
                stat(p.actual >= p.target.amount ? "Gehaald" : "Verschil", (p.actual - p.target.amount).euro,
                     detail: nil, color: p.actual >= p.target.amount ? .green : .orange, icon: "flag")
            }
            if let need = p.neededPerMonth, p.remaining > 0 {
                stat("Nodig per maand", need.euro, detail: "nog \(p.remaining.euro) in \(p.monthsLeft) mnd",
                     color: .secondary, icon: "chart.line.uptrend.xyaxis")
            } else if p.remaining == 0 {
                stat("Target gehaald", p.actual.euro, detail: "\((p.actual - p.target.amount).euro) erboven", color: .green, icon: "checkmark.seal")
            }
        }
    }

    private func stat(_ label: String, _ value: String, detail: String?, color: Color, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(label, systemImage: icon).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                .foregroundStyle(color == .secondary ? .primary : color).lineLimit(1).minimumScaleFactor(0.7)
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Instellen

struct TargetsSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Local private var year: Int
    @Local private var draft: YearTarget

    init(year: Int) {
        _year = Local(wrappedValue: year)
        _draft = Local(wrappedValue: YearTarget(year: year))
    }

    private var years: [Int] {
        let now = Date().year
        return Array(Set(store.years + [now, now + 1])).sorted(by: >)
    }

    var body: some View {
        let months = draft.months
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("Targets").font(.system(size: 28, weight: .semibold)).tracking(-0.6)
                        Spacer()
                        Picker("Jaar", selection: Binding(get: { year }, set: { load($0) })) {
                            ForEach(years, id: \.self) { Text(String($0)).tag($0) }
                        }
                        .fixedSize()
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        CardHeader(icon: "target", title: "Jaartarget \(String(year))", subtitle: "Gefactureerde omzet, praktijken en spoedposten samen")
                        HStack(alignment: .bottom, spacing: 12) {
                            LabeledField(label: "Target voor het hele jaar") {
                                NumberField(value: $draft.amount, prefix: "€", digits: 0, autofocus: draft.amount == 0)
                            }
                            .frame(width: 240)
                            if let last = store.target(for: year - 1), draft.amount == 0 {
                                Button("Zelfde als \(String(year - 1)) (\(last.amount.euro))") { draft.amount = last.amount }
                            }
                            Spacer()
                        }
                        if draft.isOverbooked {
                            Label("De aangepaste maanden zijn samen \(draft.overridesTotal.euro), meer dan het jaartarget. De andere maanden staan op € 0.",
                                  systemImage: "exclamationmark.triangle")
                                .font(.callout).foregroundStyle(.orange)
                        }
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 12) {
                        CardHeader(icon: "calendar", title: "Per maand",
                                   subtitle: "Pas een maand aan voor bijv. verlof; het verschil gaat gelijk over de andere maanden") {
                            if !draft.monthOverrides.isEmpty {
                                Button("Alles gelijk verdelen") { draft.monthOverrides = [:] }.buttonStyle(.link)
                            }
                        }
                        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                            ForEach(0..<6, id: \.self) { row in
                                GridRow {
                                    monthRow(row + 1, months)
                                    monthRow(row + 7, months)
                                }
                            }
                        }
                    }
                    .card()
                    .disabled(draft.amount == 0)
                    .opacity(draft.amount == 0 ? 0.5 : 1)
                }
                .padding(24)
            }
            HStack {
                if store.target(for: year) != nil {
                    Button("Verwijder target", role: .destructive) {
                        store.setTarget(YearTarget(year: year)); dismiss()
                    }
                }
                Spacer()
                Text("Som maanden: \(months.values.reduce(0, +).euro)").font(.callout).foregroundStyle(.secondary).monospacedDigit()
                Button("Annuleren") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Bewaar") {
                    commitEditing()
                    DispatchQueue.main.async { store.setTarget(draft); dismiss() }
                }
                .keyboardShortcut("s", modifiers: .command)
                .buttonStyle(.borderedProminent)
            }
            .padding(14)
            .background(.bar)
        }
        .background(CanvasBackground())
        .frame(width: 720, height: 680)
        .onAppear { load(year) }
    }

    private func load(_ y: Int) {
        year = y
        draft = store.data.targets.first { $0.year == y } ?? YearTarget(year: y)
    }

    private func monthRow(_ m: Int, _ months: [Int: Decimal]) -> some View {
        let name = Fmt.month.string(from: nlCalendar.date(from: DateComponents(year: year, month: m, day: 1)) ?? Date()).capitalized
        let fixed = draft.monthOverrides[m] != nil
        return HStack(spacing: 8) {
            Text(name).frame(width: 84, alignment: .leading)
            if fixed {
                NumberField(value: Binding(get: { draft.monthOverrides[m] ?? 0 }, set: { draft.monthOverrides[m] = $0 }),
                            prefix: "€", digits: 0, compact: true)
                    .frame(width: 120)
                Button { draft.monthOverrides[m] = nil } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.borderless)
                    .help("Terug naar automatisch verdelen")
                    .accessibilityLabel("\(name) automatisch verdelen")
            } else {
                Text((months[m] ?? 0).euro).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 120, alignment: .trailing)
                Button("Pas aan") { draft.monthOverrides[m] = months[m] ?? 0 }
                    .buttonStyle(.link).font(.callout)
                    .help("Zet een eigen target voor \(name), bijv. lager door verlof")
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 28)
    }
}
