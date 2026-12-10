import SwiftUI
import AppKit
import PDFKit
import UniformTypeIdentifiers

// Aankoopfacturen (uitgaven). De PDF's staan als gewone bestanden in de gegevensmap:
//   <gegevensmap>/Aankoopfacturen/<jaar>/<datum> <leverancier> <nummer>.pdf
// Verwijderde uitgaven: de PDF gaat naar Aankoopfacturen/Verwijderd (bewaarplicht).

// MARK: - Uit de PDF lezen

struct ExpensePDFInfo: Equatable {
    var supplier: String?
    var number: String?
    var date: Date?
    var total: Decimal?
    var vat: Decimal?

    static func read(_ url: URL) -> ExpensePDFInfo {
        let text = PDFDocument(url: url)?.string ?? ""
        let base = ImportedPDFInfo.parse(text)
        var info = ExpensePDFInfo(number: base.number, date: base.date, total: base.total)
        info.vat = vatAmount(in: text)
        info.supplier = supplier(in: text) ?? supplierFromFileName(url.deletingPathExtension().lastPathComponent)
        return info
    }

    /// Btw-bedrag: het hoogste bedrag op een regel met 'btw' of 'vat' (geen percentages).
    private static func vatAmount(in text: String) -> Decimal? {
        guard let re = try? NSRegularExpression(pattern: #"(?im)^.*\b(?:btw|vat|omzetbelasting)\b[^\n]*?€?\s*(\d{1,3}(?:\.\d{3})*,\d{2}|\d+,\d{2})\s*$"#) else { return nil }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .compactMap { ImportedPDFInfo.parseAmount(ns.substring(with: $0.range(at: 1))) }
            .max()
    }

    /// Leverancier: de eerste regel met letters die geen standaardkop is (meestal de bedrijfsnaam bovenaan).
    private static func supplier(in text: String) -> String? {
        let skip = ["factuur", "invoice", "rekening", "nota", "pagina", "page", "datum", "aan:", "to:"]
        for raw in text.components(separatedBy: .newlines).prefix(12) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.count >= 3, line.count <= 60,
                  line.rangeOfCharacter(from: .letters) != nil,
                  !skip.contains(where: { line.lowercased().hasPrefix($0) }),
                  line.filter(\.isNumber).count < line.count / 2 else { continue }
            return line
        }
        return nil
    }

    private static func supplierFromFileName(_ name: String) -> String? {
        let cleaned = name.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty && $0.rangeOfCharacter(from: .decimalDigits) == nil && !["factuur", "invoice", "nota"].contains($0.lowercased()) }
            .joined(separator: " ")
        return cleaned.isEmpty ? nil : cleaned
    }
}

// MARK: - Store

extension Store {
    static let expensesFolderName = "Aankoopfacturen"

    var expensesFolder: URL { folder.appendingPathComponent(Store.expensesFolderName, isDirectory: true) }

    /// Pad in het archief: Aankoopfacturen/<jaar>/<datum> <leverancier>[ <nummer>].pdf
    func expensePath(for e: Expense) -> String {
        var name = "\(Fmt.file.string(from: e.date)) \(Store.safeFolderName(e.displayName))"
        if !e.number.isEmpty { name += " \(Store.safeFolderName(e.number))" }
        return "\(Store.expensesFolderName)/\(e.date.year)/\(name).pdf"
    }

    func expenseURL(_ e: Expense) -> URL? {
        guard let rel = e.archivedFile else { return nil }
        let url = folder.appendingPathComponent(rel)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func expense(_ id: UUID?) -> Expense? { id.flatMap { id in data.expenses.first { $0.id == id } } }

    /// Categorie die eerder voor deze leverancier gekozen is.
    func suggestedCategory(for supplier: String) -> ExpenseCategory? {
        guard !supplier.isEmpty else { return nil }
        return data.expenses.filter { $0.supplier.localizedCaseInsensitiveCompare(supplier) == .orderedSame }
            .max { $0.date < $1.date }?.category
    }

    func pickExpensePDFs(multiple: Bool) -> [URL] {
        let panel = NSOpenPanel()
        panel.message = multiple ? "Kies een of meer aankoopfacturen (PDF)." : "Kies de PDF van de aankoopfactuur."
        panel.prompt = "Importeer"
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = multiple
        return panel.runModal() == .OK ? panel.urls : []
    }

    func makeExpense(pdf url: URL?) -> Expense {
        var e = Expense()
        if let url {
            let info = ExpensePDFInfo.read(url)
            e.supplier = info.supplier ?? ""
            e.number = info.number ?? ""
            e.date = info.date ?? Date().startOfDay
            e.amount = info.total ?? 0
            e.vat = info.vat ?? 0
            e.category = suggestedCategory(for: e.supplier) ?? .overig
            expenseSources[e.id] = url
        }
        return e
    }

    /// Eén PDF → editor openen ter controle. Meerdere → allemaal toevoegen, gemarkeerd als ‘te controleren’.
    func importExpenses(_ urls: [URL]? = nil) {
        let list = (urls ?? pickExpensePDFs(multiple: true)).filter { $0.pathExtension.lowercased() == "pdf" }
        guard !list.isEmpty else { return }
        if list.count == 1 {
            editingExpense = makeExpense(pdf: list[0])
            return
        }
        var added: [Expense] = []
        for url in list {
            var e = makeExpense(pdf: url)
            e.needsReview = true
            added.append(e)
        }
        undoable("Importeer aankoopfacturen") { data.expenses.append(contentsOf: added) }
        for e in added { storeExpensePDF(e.id) }
        show("\(added.count) aankoopfacturen geïmporteerd. Controleer de gegevens (gemarkeerd met ‘controleren’).")
    }

    func startNewExpense() { editingExpense = makeExpense(pdf: nil) }

    func isSaved(_ e: Expense) -> Bool { data.expenses.contains { $0.id == e.id } }

    func save(_ expense: Expense) {
        var e = expense
        e.needsReview = false
        undoable(isSaved(e) ? "Wijzig uitgave" : "Nieuwe uitgave") {
            if let i = data.expenses.firstIndex(where: { $0.id == e.id }) {
                e.archivedFile = data.expenses[i].archivedFile
                data.expenses[i] = e
            } else {
                data.expenses.append(e)
            }
        }
        storeExpensePDF(e.id)
    }

    /// Kopieert een nieuw gekozen PDF naar het archief, of verplaatst hem als datum/leverancier/nummer veranderde.
    func storeExpensePDF(_ id: UUID) {
        guard unavailableReason == nil, let i = data.expenses.firstIndex(where: { $0.id == id }) else { return }
        let e = data.expenses[i]
        let fm = FileManager.default
        var rel = expensePath(for: e)
        do {
            if let source = expenseSources.removeValue(forKey: id) {
                if let existing = expenseURL(e) { moveToDeleted(existing) }
                rel = uniquePath(rel)
                let dest = folder.appendingPathComponent(rel)
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Store.writeCoordinated(Data(contentsOf: source), to: dest)
            } else if let existing = expenseURL(e), e.archivedFile != rel {
                rel = uniquePath(rel)
                let dest = folder.appendingPathComponent(rel)
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: existing, to: dest)
            } else {
                return
            }
            data.expenses[i].archivedFile = rel
        } catch {
            alert = "PDF van de aankoopfactuur bewaren mislukt: \(error.localizedDescription)"
        }
    }

    /// Voegt " (2)" enz. toe als er al een ander bestand met deze naam staat.
    private func uniquePath(_ rel: String) -> String {
        let fm = FileManager.default
        var candidate = rel, n = 2
        let base = (rel as NSString).deletingPathExtension
        while fm.fileExists(atPath: folder.appendingPathComponent(candidate).path) {
            candidate = "\(base) (\(n)).pdf"; n += 1
        }
        return candidate
    }

    private func moveToDeleted(_ url: URL) {
        let fm = FileManager.default
        let dest = expensesFolder.appendingPathComponent("Verwijderd", isDirectory: true)
        try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
        var target = dest.appendingPathComponent(url.lastPathComponent)
        if fm.fileExists(atPath: target.path) {
            let stamp = DateFormatter.versionStamp.string(from: Date())
            target = dest.appendingPathComponent(url.deletingPathExtension().lastPathComponent + " (\(stamp)).pdf")
        }
        try? fm.moveItem(at: url, to: target)
    }

    func delete(_ expense: Expense) {
        if let url = expenseURL(expense) { moveToDeleted(url) }
        undoable("Verwijder uitgave") { data.expenses.removeAll { $0.id == expense.id } }
        show("Uitgave van \(expense.displayName) verwijderd. De PDF staat in Aankoopfacturen/Verwijderd.")
    }

    func openExpensePDF(_ e: Expense) {
        if let url = expenseURL(e) { NSWorkspace.shared.open(url) }
    }

    func openExpensesFolder() {
        try? FileManager.default.createDirectory(at: expensesFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(expensesFolder)
    }
}

// MARK: - Pagina

struct ExpensesView: View {
    @EnvironmentObject var store: Store
    @Local private var year: Int? = Date().year
    @Local private var category: ExpenseCategory?
    @Local private var search = ""
    @Local private var dropTargeted = false

    private var inYear: [Expense] {
        store.data.expenses.filter { year == nil || $0.date.year == year }
    }

    private var list: [Expense] {
        inYear
            .filter { category == nil || $0.category == category }
            .filter { search.isEmpty || $0.supplier.localizedCaseInsensitiveContains(search)
                || $0.description.localizedCaseInsensitiveContains(search) || $0.number.localizedCaseInsensitiveContains(search) }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        let scope = inYear
        let total = scope.sum(\.amount)
        let review = scope.filter(\.needsReview).count
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader("Uitgaven", subtitle: "\(total.euro) aan aankoopfacturen in \(year.map(String.init) ?? "alle jaren")") {
                    YearPicker(year: $year)
                    Button { store.openExpensesFolder() } label: { Label("Map", systemImage: "folder") }
                        .help("Open de map Aankoopfacturen in de Finder")
                    Button { store.startNewExpense() } label: { Label("Zonder PDF", systemImage: "plus") }
                        .help("Voer een uitgave in zonder PDF (bijv. een bonnetje dat je later toevoegt)")
                    PrimaryToolbarButton(title: "Importeer…", icon: "tray.and.arrow.down") { store.importExpenses() }
                        .help("Importeer een of meer aankoopfacturen (PDF). Je kunt PDF's ook op deze pagina slepen.")
                }
                .padding(.bottom, 8)

                if store.data.expenses.isEmpty {
                    EmptyState(icon: "cart", title: "Nog geen aankoopfacturen",
                               message: "Importeer de PDF's van je aankoopfacturen, of sleep ze hierheen. Ze worden bewaard in Aankoopfacturen/<jaar> in de gegevensmap en tellen mee in de statistieken.",
                               primary: ("Importeer…", { store.importExpenses() }),
                               secondary: ("Zonder PDF", { store.startNewExpense() }))
                        .card()
                } else {
                    HStack(spacing: 12) {
                        CompactMetric(icon: "cart", label: "Totaal", value: total.euro, detail: "\(scope.count) facturen")
                        CompactMetric(icon: "percent", label: "Waarvan btw", value: scope.sum(\.vat).euro)
                        CompactMetric(icon: "calendar", label: "Gemiddeld per maand",
                                      value: (total / Decimal(monthsCovered)).rounded(0).euro)
                        CompactMetric(icon: "exclamationmark.circle", label: "Te controleren", value: "\(review)",
                                      detail: review == 0 ? "alles gecontroleerd" : "geïmporteerd, nog niet nagekeken",
                                      detailColor: review == 0 ? .green : .orange)
                    }
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .top, spacing: 16) {
                        listCard.frame(maxWidth: .infinity)
                        categoriesCard(scope).frame(width: 320)
                    }
                }
            }
            .padding(.horizontal, 28).padding(.bottom, 28).padding(.top, 6)
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
        .canvas()
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .background(accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(Label("Laat los om te importeren", systemImage: "tray.and.arrow.down").font(.title3.weight(.semibold)))
                    .padding(16)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            store.importExpenses(urls)
            return urls.contains { $0.pathExtension.lowercased() == "pdf" }
        } isTargeted: { dropTargeted = $0 }
        .navigationTitle("Uitgaven")
    }

    /// Aantal maanden voor het gemiddelde: in het huidige jaar tot en met deze maand.
    private var monthsCovered: Int {
        guard let year else {
            let years = Set(store.data.expenses.map(\.date.year))
            return max(1, years.count * 12)
        }
        return year == Date().year ? Date().month : 12
    }

    private var listCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                CardHeader(icon: "doc.text", title: "Aankoopfacturen",
                           subtitle: category.map { "\($0.rawValue) · \(list.count)" } ?? "\(list.count) in deze periode")
                if category != nil {
                    Button("Alle categorieën") { category = nil }.buttonStyle(.link)
                }
                SearchField("Zoeken", text: $search, width: 200)
            }
            if list.isEmpty {
                EmptyState(icon: "magnifyingglass", title: "Geen aankoopfacturen gevonden",
                           message: "Er zijn geen aankoopfacturen die passen bij je keuze.",
                           primary: ("Wis filters", { category = nil; search = "" }), compact: true)
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Text("Datum").frame(width: 86, alignment: .leading)
                        Text("Leverancier").frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
                        Text("Categorie").frame(width: 170, alignment: .leading)
                        Text("Bedrag").frame(width: 100, alignment: .trailing)
                        Color.clear.frame(width: 34)
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 12).padding(.bottom, 8)
                    .overlay(alignment: .bottom) { Divider().opacity(0.6) }
                    ForEach(list) { ExpenseRow(expense: $0) }
                }
            }
        }
        .card(padding: 18)
    }

    private func categoriesCard(_ scope: [Expense]) -> some View {
        let total = scope.sum(\.amount)
        let rows = ExpenseCategory.allCases
            .map { c in (c, scope.filter { $0.category == c }.sum(\.amount)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
        return VStack(alignment: .leading, spacing: 14) {
            CardHeader(icon: "chart.pie", title: "Per categorie", subtitle: "Klik om te filteren")
            ForEach(rows, id: \.0) { c, amount in
                Button { category = category == c ? nil : c } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Label(c.rawValue, systemImage: c.icon).lineLimit(1)
                            Spacer()
                            Text(amount.euro).monospacedDigit()
                        }
                        .font(.callout.weight(category == c ? .semibold : .regular))
                        CapsuleBar(fraction: total > 0 ? (amount / total).double : 0, height: 6)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(category == c ? .isSelected : [])
            }
            if rows.isEmpty {
                Text("Geen uitgaven in deze periode.").foregroundStyle(.secondary)
            }
        }
        .card()
    }
}

struct ExpenseRow: View {
    @EnvironmentObject var store: Store
    let expense: Expense
    @Local private var hovering = false

    init(expense: Expense) { self.expense = expense }

    var body: some View {
        HStack(spacing: 12) {
            Button { store.editingExpense = expense } label: {
                HStack(spacing: 12) {
                    Text(expense.date.short).monospacedDigit().frame(width: 86, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(expense.displayName).fontWeight(.medium).lineLimit(1)
                            if expense.needsReview {
                                Text("controleren").font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(Color.orange.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.orange)
                            }
                        }
                        let sub = [expense.description, expense.number].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !sub.isEmpty { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
                    Label(expense.category.rawValue, systemImage: expense.category.icon)
                        .foregroundStyle(.secondary).lineLimit(1)
                        .frame(width: 170, alignment: .leading)
                    Text(expense.amount.euro).monospacedDigit().fontWeight(.medium).frame(width: 100, alignment: .trailing)
                }
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Bewerk deze uitgave")

            if store.expenseURL(expense) != nil {
                Button { store.openExpensePDF(expense) } label: {
                    PDFBadge().opacity(0.8).frame(width: 34, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open PDF")
                .accessibilityLabel("PDF van aankoopfactuur \(expense.displayName)")
            } else {
                Text("—").foregroundStyle(.tertiary).frame(width: 34).help("Geen PDF")
            }
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 4)
        .background(hovering ? Color.well : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .rowSeparator()
        .onHover { h in withAnimation(.easeOut(duration: 0.1)) { hovering = h } }
        .contextMenu {
            Button("Bewerk…") { store.editingExpense = expense }
            Button("Open PDF") { store.openExpensePDF(expense) }.disabled(store.expenseURL(expense) == nil)
            Button("Toon in Finder") {
                if let url = store.expenseURL(expense) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            .disabled(store.expenseURL(expense) == nil)
            Divider()
            Button("Verwijder", role: .destructive) { store.delete(expense) }
        }
    }
}

// MARK: - Bewerken

struct ExpenseEditorView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Local var draft: Expense
    let isNew: Bool
    @Local private var original: Expense?
    @Local private var confirmDelete = false
    @Local private var pdf: URL?

    init(draft: Expense, isNew: Bool) {
        _draft = Local(wrappedValue: draft)
        self.isNew = isNew
    }

    private var problem: String? {
        if draft.supplier.trimmingCharacters(in: .whitespaces).isEmpty { return "Vul de leverancier in." }
        if draft.amount == 0 { return "Vul het bedrag in." }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(isNew ? "Aankoopfactuur" : draft.displayName)
                        .font(.system(size: 28, weight: .semibold)).tracking(-0.6)
                    if draft.needsReview {
                        Callout(icon: "exclamationmark.circle", tint: .orange, title: "Controleer deze gegevens",
                                text: "Leverancier, datum en bedragen zijn uit de PDF gehaald. Kijk ze na en bewaar.")
                    }
                    pdfCard
                    VStack(alignment: .leading, spacing: 14) {
                        CardHeader(icon: "doc.text", title: "Gegevens")
                        HStack(alignment: .top, spacing: 12) {
                            LabeledField(label: "Leverancier") {
                                InputField("Bijv. VvAA", text: Binding(get: { draft.supplier }, set: { new in
                                    draft.supplier = new
                                    if isNew, let c = store.suggestedCategory(for: new) { draft.category = c }
                                }), icon: "building.2", invalid: draft.supplier.isEmpty, autofocus: draft.supplier.isEmpty)
                            }
                            LabeledField(label: "Factuurnummer") { InputField("Optioneel", text: $draft.number, icon: "number") }
                                .frame(width: 200)
                        }
                        LabeledField(label: "Omschrijving") { InputField("Bijv. beroepsaansprakelijkheidsverzekering 2026", text: $draft.description) }
                        HStack(alignment: .top, spacing: 12) {
                            LabeledField(label: "Factuurdatum") { DateField(date: $draft.date) }
                            LabeledField(label: "Categorie") {
                                MenuField(placeholder: "Categorie", selection: $draft.category,
                                          options: ExpenseCategory.allCases.map { ($0, $0.rawValue) })
                            }
                        }
                        HStack(alignment: .top, spacing: 12) {
                            LabeledField(label: "Bedrag incl. btw") { NumberField(value: $draft.amount, prefix: "€") }
                            LabeledField(label: "Waarvan btw", hint: "Als vrijgestelde zorgverlener kun je btw meestal niet terugvragen") {
                                NumberField(value: $draft.vat, prefix: "€")
                            }
                        }
                        HStack(alignment: .top, spacing: 12) {
                            LabeledField(label: "Betaald") {
                                ToggleRow(title: draft.isPaid ? "Betaald" : "Nog niet betaald",
                                          isOn: Binding(get: { draft.isPaid }, set: { draft.paidDate = $0 ? (draft.paidDate ?? draft.date) : nil }))
                            }
                            LabeledField(label: "Betaaldatum") {
                                if draft.isPaid {
                                    DateField(date: Binding(get: { draft.paidDate ?? draft.date }, set: { draft.paidDate = $0 }))
                                } else {
                                    Text("—").foregroundStyle(.secondary).frame(minHeight: 32, alignment: .leading)
                                }
                            }
                        }
                        LabeledField(label: "Notities") { InputField("Alleen voor jezelf", text: $draft.notes, axis: .vertical) }
                    }
                    .card()
                }
                .padding(24)
            }
            HStack {
                if !isNew { Button("Verwijderen…", role: .destructive) { confirmDelete = true } }
                if let problem {
                    Label(problem, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.orange)
                }
                Spacer()
                Button("Annuleren") { store.expenseSources[draft.id] = nil; dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Bewaar") { commitEditing(); DispatchQueue.main.async { store.save(draft); dismiss() } }
                    .keyboardShortcut("s", modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(problem != nil)
            }
            .padding(14)
            .background(.bar)
        }
        .background(CanvasBackground())
        .frame(minWidth: 680, idealWidth: 720, minHeight: 600, idealHeight: 700)
        .onAppear {
            if original == nil { original = draft }
            pdf = store.expenseSources[draft.id] ?? store.expenseURL(draft)
        }
        .confirmationDialog("Uitgave van \(draft.displayName) verwijderen?", isPresented: $confirmDelete) {
            Button("Verwijderen", role: .destructive) { store.delete(draft); dismiss() }
        } message: {
            Text("De PDF gaat naar Aankoopfacturen/Verwijderd. Je kunt dit ongedaan maken met ⌘Z.")
        }
    }

    private var pdfCard: some View {
        HStack(spacing: 12) {
            IconWell(icon: pdf == nil ? "doc.badge.plus" : "doc.richtext")
            VStack(alignment: .leading, spacing: 2) {
                Text(pdf?.lastPathComponent ?? "Geen PDF").fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(pdf == nil ? "Voeg de PDF toe; die wordt bewaard in Aankoopfacturen/\(String(draft.date.year))."
                                : "Wordt bewaard als \(store.expensePath(for: draft))")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let pdf {
                Button("Open") { NSWorkspace.shared.open(pdf) }
            }
            Button(pdf == nil ? "Kies PDF…" : "Vervang…") {
                guard let url = store.pickExpensePDFs(multiple: false).first else { return }
                store.expenseSources[draft.id] = url
                pdf = url
                let info = ExpensePDFInfo.read(url)
                if draft.supplier.isEmpty { draft.supplier = info.supplier ?? "" }
                if draft.amount == 0 { draft.amount = info.total ?? 0 }
                if draft.vat == 0 { draft.vat = info.vat ?? 0 }
                if draft.number.isEmpty { draft.number = info.number ?? "" }
                if isNew, let d = info.date { draft.date = d }
            }
        }
        .card(padding: 16)
    }
}
