import Foundation

// MARK: - Standaardteksten voor e-mails

/// De soorten e-mail die MediKas opstelt.
enum EmailKind: String, CaseIterable, Identifiable, Codable {
    case invoice, credit, correction
    var id: Self { self }

    var label: String {
        switch self {
        case .invoice: "Factuur"
        case .credit: "Creditfactuur"
        case .correction: "Correctie"
        }
    }

    var explanation: String {
        switch self {
        case .invoice: "Voor een gewone factuur."
        case .credit: "Voor een losse creditfactuur, die een eerdere factuur volledig crediteert."
        case .correction: "Voor een gecorrigeerde factuur: de creditfactuur van de oude factuur en de nieuwe factuur gaan samen mee."
        }
    }

    /// Placeholders die in deze soort e-mail iets betekenen.
    var placeholders: [EmailPlaceholder] {
        let common: [EmailPlaceholder] = [.aanhef, .contactpersoon, .praktijk, .factuur, .bedrag, .vervaldatum, .periode]
        let sender: [EmailPlaceholder] = [.naam, .handelsnaam, .afzender]
        switch self {
        case .invoice: return common + sender
        case .credit: return common.filter { $0 != .vervaldatum } + [.origineleFactuur] + sender
        case .correction: return common + [.origineleFactuur, .creditfactuur] + sender
        }
    }
}

enum EmailPlaceholder: String, CaseIterable, Identifiable {
    case aanhef = "{AANHEF}"
    case contactpersoon = "{CONTACTPERSOON}"
    case praktijk = "{PRAKTIJK}"
    case factuur = "{FACTUUR}"
    case bedrag = "{BEDRAG}"
    case vervaldatum = "{VERVALDATUM}"
    case periode = "{PERIODE}"
    case origineleFactuur = "{ORIGINELE_FACTUUR}"
    case creditfactuur = "{CREDITFACTUUR}"
    case naam = "{NAAM}"
    case handelsnaam = "{HANDELSNAAM}"
    case afzender = "{AFZENDER}"
    var id: Self { self }

    var help: String {
        switch self {
        case .aanhef: "Hele aanhef mét ‘Beste’ en komma: ‘Beste Henk,’ (contactpersoon van de praktijk), of ‘Beste collega’s,’ als die leeg is. Zet er dus zelf geen ‘Beste’ voor."
        case .contactpersoon: "Alleen de naam, bijv. ‘Henk’ (veld Contactpersoon bij de praktijk). Voor een eigen aanhef: ‘Hoi {CONTACTPERSOON},’"
        case .praktijk: "Naam van de praktijk"
        case .factuur: "Nummer van deze factuur"
        case .bedrag: "Totaalbedrag"
        case .vervaldatum: "Uiterste betaaldatum"
        case .periode: "Periode van de waarneming (bijv. maart 2026)"
        case .origineleFactuur: "Nummer van de factuur die wordt gecrediteerd"
        case .creditfactuur: "Nummer van de creditfactuur"
        case .naam: "Je naam (anders de bedrijfsnaam)"
        case .handelsnaam: "Je handelsnaam"
        case .afzender: "Handelsnaam, anders bedrijfsnaam"
        }
    }
}

struct EmailTemplate: Codable, Equatable {
    var subject = ""
    var body = ""
}

struct EmailTemplates: Codable, Equatable {
    var invoice = EmailTemplates.standard(.invoice)
    var credit = EmailTemplates.standard(.credit)
    var correction = EmailTemplates.standard(.correction)

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        invoice = c.value(.invoice, EmailTemplates.standard(.invoice))
        credit = c.value(.credit, EmailTemplates.standard(.credit))
        correction = c.value(.correction, EmailTemplates.standard(.correction))
    }

    subscript(kind: EmailKind) -> EmailTemplate {
        get {
            switch kind {
            case .invoice: invoice
            case .credit: credit
            case .correction: correction
            }
        }
        set {
            switch kind {
            case .invoice: invoice = newValue
            case .credit: credit = newValue
            case .correction: correction = newValue
            }
        }
    }

    private static let signature = """
    Met vriendelijke groet,

    {NAAM}
    {HANDELSNAAM}
    """

    /// De oorspronkelijke teksten van MediKas.
    static func standard(_ kind: EmailKind) -> EmailTemplate {
        switch kind {
        case .invoice:
            EmailTemplate(subject: "Factuur {FACTUUR} – {AFZENDER}", body: """
            {AANHEF}

            Hierbij stuur ik de factuur {FACTUUR} voor de waarneming ({PERIODE}). Het totaalbedrag is {BEDRAG}, te voldoen vóór {VERVALDATUM}.

            \(signature)
            """)
        case .credit:
            EmailTemplate(subject: "Creditfactuur {FACTUUR} – {AFZENDER}", body: """
            {AANHEF}

            Hierbij stuur ik creditfactuur {FACTUUR}, waarmee factuur {ORIGINELE_FACTUUR} volledig wordt gecrediteerd. U hoeft hiervoor niets te betalen.

            \(signature)
            """)
        case .correction:
            EmailTemplate(subject: "Factuur {FACTUUR} – {AFZENDER}", body: """
            {AANHEF}

            Factuur {ORIGINELE_FACTUUR} bevatte een fout. Daarom stuur ik creditfactuur {CREDITFACTUUR}, die factuur {ORIGINELE_FACTUUR} ongedaan maakt, en de gecorrigeerde factuur {FACTUUR}. Het totaalbedrag van de nieuwe factuur is {BEDRAG}, te voldoen vóór {VERVALDATUM}. Excuses voor het ongemak.

            \(signature)
            """)
        }
    }
}

// MARK: - Invullen

enum EmailText {
    /// Vult het sjabloon voor deze factuur in. `original`/`credit` alleen bij een correctie.
    static func compose(_ kind: EmailKind, invoice: Invoice, original: Invoice? = nil, credit: Invoice? = nil,
                        settings s: BusinessSettings) -> (subject: String, body: String) {
        let contact = invoice.billTo.contactPerson
        let values: [EmailPlaceholder: String] = [
            .aanhef: contact.isEmpty ? "Beste collega's," : "Beste \(contact),",
            .contactpersoon: contact,
            .praktijk: invoice.billTo.displayName,
            .factuur: invoice.number,
            .bedrag: invoice.total.euro,
            .vervaldatum: invoice.dueDate.long,
            .periode: invoice.periodText,
            .origineleFactuur: original?.number ?? invoice.relatedNumber,
            .creditfactuur: credit?.number ?? "",
            .naam: s.ownerName.isEmpty ? s.practiceName : s.ownerName,
            .handelsnaam: s.tradeName,
            .afzender: s.displayName,
        ]
        let template = s.emails[kind]
        return (fill(template.subject, values).replacingOccurrences(of: "\n", with: " "), fill(template.body, values))
    }

    private static func fill(_ text: String, _ values: [EmailPlaceholder: String]) -> String {
        var out = text
        for (key, value) in values { out = out.replacingOccurrences(of: key.rawValue, with: value) }
        // Lege placeholders netjes opruimen: "()" en spaties/regels die daardoor overblijven.
        out = out.replacingOccurrences(of: " ()", with: "").replacingOccurrences(of: "()", with: "")
        let lines = out.components(separatedBy: "\n").map { line in
            line.replacingOccurrences(of: "  ", with: " ").replacingOccurrences(of: " .", with: ".")
                .replacingOccurrences(of: " ,", with: ",").trimmingCharacters(in: .whitespaces)
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
