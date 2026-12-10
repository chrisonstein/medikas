import Foundation
import SwiftUI

// Alle modellen decoderen "toegeeflijk": ontbrekende velden krijgen hun standaardwaarde,
// zodat oude databestanden blijven werken als er later velden bijkomen.
extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}

// MARK: - Bedrijfsgegevens

struct BusinessSettings: Codable, Equatable {
    var practiceName = ""
    var tradeName = ""
    var ownerName = ""
    var title = ""
    var address = ""
    var postalCode = ""
    var city = ""
    var phone = ""
    var email = ""
    var website = ""
    var kvk = ""
    var agb = ""
    var big = ""
    var vatNumber = ""
    var iban = ""
    var bic = ""
    var accountHolder = ""

    var defaultHourlyRate: Decimal = 0
    var defaultKmRate: Decimal = Decimal(string: "0.23")!
    var paymentTermDays = 30
    var invoicePrefix = ""
    var defaultLineDescription = ""
    var vatText = "Vrijgesteld van btw o.g.v. art. 11 lid 1 sub g Wet OB 1968."
    var paymentText = "Gelieve het totaalbedrag binnen {TERMIJN} dagen over te maken op {IBAN} t.n.v. {NAAM}, onder vermelding van factuurnummer {FACTUUR}."
    var closingText = ""
    /// Bewaar automatisch een PDF van elke verstuurde factuur in de gegevensmap.
    var archivePDFs = true
    /// Archief per jaar én per maand indelen (Facturen/2026/03 maart/).
    var archiveByMonth = false
    /// Huisstijl van de factuur (sjabloon, kleuren, lettertypen, patroon).
    var style = InvoiceStyle()
    /// Standaardteksten (onderwerp en tekst) voor de e-mails.
    var emails = EmailTemplates()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = BusinessSettings()
        practiceName = c.value(.practiceName, d.practiceName)
        tradeName = c.value(.tradeName, d.tradeName)
        ownerName = c.value(.ownerName, d.ownerName)
        title = c.value(.title, d.title)
        address = c.value(.address, d.address)
        postalCode = c.value(.postalCode, d.postalCode)
        city = c.value(.city, d.city)
        phone = c.value(.phone, d.phone)
        email = c.value(.email, d.email)
        website = c.value(.website, d.website)
        kvk = c.value(.kvk, d.kvk)
        agb = c.value(.agb, d.agb)
        big = c.value(.big, d.big)
        vatNumber = c.value(.vatNumber, d.vatNumber)
        iban = c.value(.iban, d.iban)
        bic = c.value(.bic, d.bic)
        accountHolder = c.value(.accountHolder, d.accountHolder)
        defaultHourlyRate = c.value(.defaultHourlyRate, d.defaultHourlyRate)
        defaultKmRate = c.value(.defaultKmRate, d.defaultKmRate)
        paymentTermDays = c.value(.paymentTermDays, d.paymentTermDays)
        invoicePrefix = c.value(.invoicePrefix, d.invoicePrefix)
        defaultLineDescription = c.value(.defaultLineDescription, d.defaultLineDescription)
        vatText = c.value(.vatText, d.vatText)
        paymentText = c.value(.paymentText, d.paymentText)
        closingText = c.value(.closingText, d.closingText)
        archivePDFs = c.value(.archivePDFs, d.archivePDFs)
        archiveByMonth = c.value(.archiveByMonth, d.archiveByMonth)
        style = c.value(.style, d.style)
        emails = c.value(.emails, d.emails)
    }

    var isIncomplete: Bool { practiceName.isEmpty || ownerName.isEmpty || iban.isEmpty || defaultHourlyRate == 0 }
    var holder: String { accountHolder.isEmpty ? (ownerName.isEmpty ? practiceName : ownerName) : accountHolder }
    /// Naam voor kopjes: handelsnaam, anders bedrijfsnaam, anders de app-naam.
    var displayName: String { !tradeName.isEmpty ? tradeName : (!practiceName.isEmpty ? practiceName : "MediKas") }
}

// MARK: - Relatie (praktijk of spoedpost)

/// Soort opdrachtgever. Spoedposten (huisartsenposten) worden apart getoond en zijn in de
/// statistieken als aparte inkomstenbron te filteren.
enum ClientKind: String, Codable, CaseIterable, Identifiable {
    case praktijk, spoedpost
    var id: Self { self }

    var label: String { self == .praktijk ? "Praktijk" : "Spoedpost" }
    var plural: String { self == .praktijk ? "Praktijken" : "Spoedposten" }
    var icon: String { self == .praktijk ? "cross.case" : "light.beacon.max" }
}

struct Client: Identifiable, Codable, Hashable {
    var id = UUID()
    var kind: ClientKind = .praktijk
    var name = ""
    var contactPerson = ""
    var address = ""
    var postalCode = ""
    var city = ""
    var email = ""
    /// 0 = standaard uurtarief uit instellingen
    var hourlyRate: Decimal = 0
    /// 0 = standaard km-tarief uit instellingen
    var kmRate: Decimal = 0
    /// Woon-werk kilometers per werkdag (retour)
    var commuteKm: Decimal = 0
    var notes = ""
    var archived = false
    /// Naam van de map in Waarnemingsovereenkomsten ("" = nog geen documenten). Volgt de praktijknaam.
    var documentsFolder = ""

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Client()
        id = c.value(.id, UUID())
        kind = c.value(.kind, d.kind)
        name = c.value(.name, d.name)
        contactPerson = c.value(.contactPerson, d.contactPerson)
        address = c.value(.address, d.address)
        postalCode = c.value(.postalCode, d.postalCode)
        city = c.value(.city, d.city)
        email = c.value(.email, d.email)
        hourlyRate = c.value(.hourlyRate, d.hourlyRate)
        kmRate = c.value(.kmRate, d.kmRate)
        commuteKm = c.value(.commuteKm, d.commuteKm)
        notes = c.value(.notes, d.notes)
        archived = c.value(.archived, d.archived)
        documentsFolder = c.value(.documentsFolder, d.documentsFolder)
    }

    var displayName: String { name.isEmpty ? (kind == .spoedpost ? "Naamloze spoedpost" : "Naamloze praktijk") : name }
}

// MARK: - Factuurregel (één werkdag)

struct WorkLine: Identifiable, Codable, Hashable {
    var id = UUID()
    var date = Date().startOfDay
    var description = ""
    var hours: Decimal = 0
    var hourlyRate: Decimal = 0
    var commuteKm: Decimal = 0
    var visitKm: Decimal = 0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WorkLine()
        id = c.value(.id, UUID())
        date = c.value(.date, d.date)
        description = c.value(.description, d.description)
        hours = c.value(.hours, d.hours)
        hourlyRate = c.value(.hourlyRate, d.hourlyRate)
        commuteKm = c.value(.commuteKm, d.commuteKm)
        visitKm = c.value(.visitKm, d.visitKm)
    }

    var totalKm: Decimal { commuteKm + visitKm }
    var hoursAmount: Decimal { (hours * hourlyRate).rounded() }
}

// MARK: - Betaling

struct Payment: Identifiable, Codable, Hashable {
    var id = UUID()
    var date = Date().startOfDay
    var amount: Decimal = 0
    var note = ""

    init(date: Date = Date().startOfDay, amount: Decimal = 0, note: String = "") {
        self.date = date; self.amount = amount; self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        date = c.value(.date, Date())
        amount = c.value(.amount, 0)
        note = c.value(.note, "")
    }
}

// MARK: - Factuur

enum InvoiceStatus: String, CaseIterable, Identifiable {
    case concept = "Concept"
    case open = "Open"
    case partial = "Deels betaald"
    case overdue = "Te laat"
    case paid = "Betaald"
    case credited = "Gecrediteerd"
    case creditNote = "Creditfactuur"
    var id: Self { self }

    var color: Color {
        switch self {
        case .concept: .gray
        case .open: .blue
        case .partial: .orange
        case .overdue: .red
        case .paid: .green
        case .credited: .secondary
        case .creditNote: .purple
        }
    }
}

enum InvoiceKind: String, Codable {
    case normal, credit
}

struct Invoice: Identifiable, Codable, Hashable {
    var id = UUID()
    var number = ""
    var clientID: UUID?
    /// Kopie van de praktijkgegevens op het moment van opslaan (zodat oude facturen niet veranderen).
    var billTo = Client()
    var date = Date().startOfDay
    var dueDate = Date().startOfDay.adding(days: 30)
    var kmRate: Decimal = 0
    var lines: [WorkLine] = []
    var payments: [Payment] = []
    /// Tekst óp de factuur.
    var notes = ""
    /// Interne opmerking (alleen in het overzicht, niet op de factuur).
    var memo = ""
    /// Kenmerk op de factuur (optioneel, bv. ordernummer of referentie van de praktijk).
    var reference = ""
    var isSent = false
    var sentDate: Date?

    // Correcties (creditfactuur + nieuwe factuur), aan elkaar gekoppeld
    var kind: InvoiceKind = .normal
    /// Creditfactuur: welke factuur wordt gecrediteerd.
    var creditsInvoiceID: UUID?
    /// Nieuwe factuur: welke factuur wordt vervangen.
    var replacesInvoiceID: UUID?
    /// Oorspronkelijke factuur: door welke creditfactuur gecrediteerd.
    var creditedByID: UUID?
    /// Oorspronkelijke factuur: door welke nieuwe factuur vervangen.
    var replacedByID: UUID?
    /// Nummer en datum van de gerelateerde factuur (voor op de PDF).
    var relatedNumber = ""
    var relatedDate: Date?
    /// Momenten waarop een al verstuurde factuur toch is aangepast.
    var editedAfterSending: [Date] = []

    /// Pad van de gearchiveerde PDF, relatief aan de gegevensmap (bv. "Facturen/2026/Factuur 2026-001 - ….pdf").
    var archivedFile: String?

    /// Buiten MediKas gemaakt en geïmporteerd. De originele PDF staat in het archief;
    /// MediKas maakt voor deze factuur nooit zelf een PDF.
    var isImported = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Invoice()
        id = c.value(.id, UUID())
        number = c.value(.number, d.number)
        clientID = c.value(.clientID, d.clientID)
        billTo = c.value(.billTo, d.billTo)
        date = c.value(.date, d.date)
        dueDate = c.value(.dueDate, d.dueDate)
        kmRate = c.value(.kmRate, d.kmRate)
        lines = c.value(.lines, d.lines)
        payments = c.value(.payments, d.payments)
        notes = c.value(.notes, d.notes)
        memo = c.value(.memo, d.memo)
        reference = c.value(.reference, d.reference)
        isSent = c.value(.isSent, d.isSent)
        sentDate = c.value(.sentDate, d.sentDate)
        kind = c.value(.kind, d.kind)
        creditsInvoiceID = c.value(.creditsInvoiceID, d.creditsInvoiceID)
        replacesInvoiceID = c.value(.replacesInvoiceID, d.replacesInvoiceID)
        creditedByID = c.value(.creditedByID, d.creditedByID)
        replacedByID = c.value(.replacedByID, d.replacedByID)
        relatedNumber = c.value(.relatedNumber, d.relatedNumber)
        relatedDate = c.value(.relatedDate, d.relatedDate)
        editedAfterSending = c.value(.editedAfterSending, d.editedAfterSending)
        archivedFile = c.value(.archivedFile, d.archivedFile)
        isImported = c.value(.isImported, d.isImported)
    }

    var sortedLines: [WorkLine] { lines.sorted { $0.date < $1.date } }
    var hours: Decimal { lines.sum(\.hours) }
    var hoursAmount: Decimal { lines.sum(\.hoursAmount) }
    var commuteKm: Decimal { lines.sum(\.commuteKm) }
    var visitKm: Decimal { lines.sum(\.visitKm) }
    var totalKm: Decimal { lines.sum(\.totalKm) }
    /// Som van de afgeronde bedragen per regel (zo telt de reiskostentabel op de PDF precies op).
    var kmAmount: Decimal { lines.sum { ($0.totalKm * kmRate).rounded() } }
    var total: Decimal { hoursAmount + kmAmount }
    var paid: Decimal { payments.sum(\.amount) }
    var isCredit: Bool { kind == .credit }
    var isCredited: Bool { creditedByID != nil }
    /// Creditfacturen en gecrediteerde facturen hoeven niet (meer) betaald te worden.
    var outstanding: Decimal { isCredit || isCredited ? 0 : max(0, total - paid) }
    /// Titel op de PDF.
    var documentTitle: String { isCredit ? "Creditfactuur" : "Factuur" }
    var lastPaymentDate: Date? { payments.map(\.date).max() }
    /// Datum waarop de factuur volledig betaald is (nil als nog niet).
    var paidDate: Date? { total > 0 && outstanding <= 0 ? lastPaymentDate : nil }

    var periodText: String {
        let dates = lines.map(\.date)
        guard let first = dates.min(), let last = dates.max() else { return "" }
        if first.month == last.month && first.year == last.year {
            return Fmt.monthYear.string(from: first)
        }
        return "\(first.short) t/m \(last.short)"
    }

    func status(asOf now: Date = Date()) -> InvoiceStatus {
        if !isSent { return .concept }
        if isCredit { return .creditNote }
        if isCredited { return .credited }
        if total > 0 && outstanding <= 0 { return .paid }
        if dueDate.startOfDay < now.startOfDay { return .overdue }
        if paid > 0 { return .partial }
        return .open
    }
}

// MARK: - Aankoopfactuur (uitgave)

enum ExpenseCategory: String, Codable, CaseIterable, Identifiable {
    case verzekeringen = "Verzekeringen"
    case nascholing = "Opleiding en nascholing"
    case lidmaatschappen = "Lidmaatschappen en registratie"
    case materiaal = "Instrumenten en materiaal"
    case kantoor = "Kantoor en software"
    case telefoon = "Telefoon en internet"
    case vervoer = "Vervoer"
    case advies = "Administratie en advies"
    case overig = "Overig"
    var id: Self { self }

    var icon: String {
        switch self {
        case .verzekeringen: "shield"
        case .nascholing: "graduationcap"
        case .lidmaatschappen: "person.text.rectangle"
        case .materiaal: "stethoscope"
        case .kantoor: "laptopcomputer"
        case .telefoon: "iphone"
        case .vervoer: "car"
        case .advies: "briefcase"
        case .overig: "square.grid.2x2"
        }
    }
}

struct Expense: Identifiable, Codable, Hashable {
    var id = UUID()
    var date = Date().startOfDay
    var supplier = ""
    var number = ""
    var description = ""
    var category: ExpenseCategory = .overig
    /// Totaalbedrag inclusief btw.
    var amount: Decimal = 0
    /// Btw-bedrag (informatief; huisartsenzorg is vrijgesteld, btw is dus meestal kosten).
    var vat: Decimal = 0
    var paidDate: Date?
    var notes = ""
    /// Pad van de PDF, relatief aan de gegevensmap (Aankoopfacturen/<jaar>/…).
    var archivedFile: String?
    /// In één keer met meerdere geïmporteerd: gegevens zijn uit de PDF geraden en nog niet gecontroleerd.
    var needsReview = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Expense()
        id = c.value(.id, UUID())
        date = c.value(.date, d.date)
        supplier = c.value(.supplier, d.supplier)
        number = c.value(.number, d.number)
        description = c.value(.description, d.description)
        category = c.value(.category, d.category)
        amount = c.value(.amount, d.amount)
        vat = c.value(.vat, d.vat)
        paidDate = c.value(.paidDate, d.paidDate)
        notes = c.value(.notes, d.notes)
        archivedFile = c.value(.archivedFile, d.archivedFile)
        needsReview = c.value(.needsReview, d.needsReview)
    }

    var displayName: String { supplier.isEmpty ? "Onbekende leverancier" : supplier }
    var isPaid: Bool { paidDate != nil }
}

// MARK: - Targets

/// Omzettarget voor één jaar. Het jaartarget wordt over de maanden verdeeld; een maand kun je
/// zelf vastzetten (bv. lager door verlof). Wat dan overblijft, gaat gelijk over de andere maanden.
struct YearTarget: Codable, Hashable, Identifiable {
    var year: Int
    var amount: Decimal = 0
    /// Vastgezette maandtargets (maand 1-12 → bedrag).
    var monthOverrides: [Int: Decimal] = [:]

    var id: Int { year }

    init(year: Int, amount: Decimal = 0) { self.year = year; self.amount = amount }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        year = try c.decode(Int.self, forKey: .year)
        amount = c.value(.amount, 0)
        monthOverrides = c.value(.monthOverrides, [:])
    }

    /// Target per maand (1-12), afgerond op hele euro's; de som is altijd het jaartarget
    /// (tenzij de vastgezette maanden samen al meer zijn).
    var months: [Int: Decimal] {
        let fixed = monthOverrides.filter { (1...12).contains($0.key) }
        let free = (1...12).filter { fixed[$0] == nil }
        let rest = max(0, amount - fixed.values.reduce(0, +))
        var result = fixed
        guard !free.isEmpty else { return result }
        let each = (rest / Decimal(free.count)).rounded(0)
        for m in free { result[m] = each }
        // Afrondingsverschil in de laatste vrije maand
        let diff = rest - each * Decimal(free.count)
        if let last = free.last { result[last] = max(0, each + diff) }
        return result
    }

    func month(_ m: Int) -> Decimal { months[m] ?? 0 }
    func quarter(_ q: Int) -> Decimal { ((q - 1) * 3 + 1...(q * 3)).reduce(0) { $0 + month($1) } }
    /// Target tot en met een maand.
    func toDate(month m: Int) -> Decimal { (1...max(1, min(12, m))).reduce(0) { $0 + month($1) } }
    var overridesTotal: Decimal { monthOverrides.values.reduce(0, +) }
    var isOverbooked: Bool { !monthOverrides.isEmpty && overridesTotal > amount }
}

// MARK: - Alles samen

struct AppData: Codable {
    var version = 1
    var settings = BusinessSettings()
    var clients: [Client] = []
    var invoices: [Invoice] = []
    var expenses: [Expense] = []
    var targets: [YearTarget] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = c.value(.version, 1)
        settings = c.value(.settings, BusinessSettings())
        clients = try c.decodeIfPresent([Client].self, forKey: .clients) ?? []
        invoices = try c.decodeIfPresent([Invoice].self, forKey: .invoices) ?? []
        expenses = try c.decodeIfPresent([Expense].self, forKey: .expenses) ?? []
        targets = c.value(.targets, [])
    }
}
