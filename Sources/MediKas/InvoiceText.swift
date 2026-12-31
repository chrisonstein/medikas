import Foundation

/// Haalt gegevens uit de tekst van een factuur-PDF. Werkt per regel, omdat facturen de waarde
/// soms achter het label zetten ("Factuurnummer: 123"), soms eronder in een tabel
/// ("Factuurnr. Omschrijving Bedrag" / "123 Verzekering 42,86"), en soms in een aparte kolom.
/// Bij twijfel liever niets dan iets verkeerds: de gebruiker vult het dan zelf aan.
struct InvoiceText {
    let lines: [String]

    init(_ text: String) {
        lines = text
            .replacingOccurrences(of: "\u{FFFC}", with: "")   // plaatje in de PDF
            .replacingOccurrences(of: #"[\p{Zs}\t]+"#, with: " ", options: .regularExpression)
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    // MARK: Factuurnummer

    private static let numberLabel = #"(?i)\b(?:factuur|invoice|nota)[ -]?(?:nummer|nr\b\.?|no\b\.?|number|num\b\.?|id\b|#)|\bnummer factuur\b"#
    /// Andere nummers die in een tabelkop vóór het factuurnummer kunnen staan.
    private static let otherNumberLabel = #"(?i)\b(?:klant|debiteur(?:en)?|relatie|order|contract|polis|customer|account|project)[ -]?(?:nummer|nr\b\.?|no\b\.?|number|id\b)"#

    var number: String? {
        for (i, line) in lines.enumerated() {
            guard let label = line.range(of: Self.numberLabel, options: .regularExpression) else { continue }
            let rest = line[label.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " :.#"))
            // Achter het label
            if let first = rest.split(separator: " ").first.map(String.init), let n = Self.asNumber(first) { return n }
            // Eronder, in een tabel: sla waarden over van nummerkolommen die ervóór staan
            let skip = Self.matches(Self.otherNumberLabel, in: String(line[..<label.lowerBound])).count
            if i + 1 < lines.count {
                let found = lines[i + 1].split(separator: " ").compactMap { Self.asNumber(String($0)) }
                if found.count > skip { return found[skip] }
            }
            // Labels en waarden in aparte kolommen: eerstvolgende regel met alleen een nummer
            if rest.isEmpty {
                for next in lines[(i + 1)...].prefix(6) where !next.contains(" ") {
                    if let n = Self.asNumber(next) { return n }
                }
            }
        }
        // "FACTUUR 2026-0012"
        for line in lines {
            if let m = Self.matches(#"(?i)^(?:factuur|invoice|nota)\s+(\S+)$"#, in: line).first, let n = Self.asNumber(m) { return n }
        }
        return nil
    }

    /// Een woord dat een factuurnummer kan zijn: minstens twee cijfers, geen datum, bedrag, postcode of IBAN.
    private static func asNumber(_ word: String) -> String? {
        let w = word.trimmingCharacters(in: CharacterSet(charactersIn: ".,:;()#"))
        guard w.filter(\.isNumber).count >= 2, w.count <= 30,
              w.range(of: #"^[A-Za-z0-9][A-Za-z0-9\-/._]*$"#, options: .regularExpression) != nil,
              dates(in: w).isEmpty, amounts(in: w).isEmpty,
              w.range(of: #"^(?:\d{4}[A-Z]{2}|[A-Z]{2}\d{2}[A-Z]{4}\d+)$"#, options: .regularExpression) == nil else { return nil }
        return w
    }

    // MARK: Datum

    var date: Date? {
        let invoiceDate = #"(?i)\b(?:factuur|nota)[ -]?datum\b|\bdatum (?:factuur|nota)\b|\binvoice date\b|\bdate of issue\b|\bissue date\b"#
        let plainDate = #"(?i)\b(?:datum|date)\b"#
        let otherDate = #"(?i)verval|uiterste|uiterlijk|\bdue\b|geboorte|lever|bestel|order"#
        if let d = date(after: invoiceDate) ?? date(after: plainDate, excluding: otherDate) { return d }
        // Geen label: de eerste datum die geen vervaldatum of periode is
        let skip = otherDate + #"|\bt/m\b|\btot\b"#
        return lines.first { $0.range(of: skip, options: .regularExpression) == nil && !Self.dates(in: $0).isEmpty }
            .flatMap { Self.dates(in: $0).first }
    }

    private func date(after label: String, excluding: String? = nil) -> Date? {
        for (i, line) in lines.enumerated() {
            guard let r = line.range(of: label, options: .regularExpression) else { continue }
            if let excluding, line.range(of: excluding, options: .regularExpression) != nil { continue }
            if let d = Self.dates(in: String(line[r.upperBound...])).first { return d }
            for next in lines[(i + 1)...].prefix(6) {
                if let d = Self.dates(in: next).first { return d }
            }
        }
        return nil
    }

    private static let monthNames = ["jan", "feb", "mrt|maa|mar", "apr", "mei|may", "jun", "jul", "aug", "sep", "okt|oct", "nov", "dec"]

    /// Alle datums op een regel: 22-10-2026, 22.10.26, 2026-10-22, 22 oktober 2026, 22 okt. 2026, October 22, 2026.
    static func dates(in s: String) -> [Date] {
        guard let re = try? NSRegularExpression(pattern:
            #"(?i)(?<![\d\-/.])(?:(\d{4})-(\d{1,2})-(\d{1,2})|(\d{1,2}) ?[-/.] ?(\d{1,2}) ?[-/.] ?(\d{4}|\d{2})|(\d{1,2})[ -]([a-z]{3,9})\.?,?[ -](\d{4})|([a-z]{3,9})\.? (\d{1,2}),? (\d{4}))(?![\d\-/])"#) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            func g(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            func month(_ name: String) -> Int? {
                monthNames.firstIndex { $0.split(separator: "|").contains { name.lowercased().hasPrefix($0) } }.map { $0 + 1 }
            }
            var y: Int?, mo: Int?, d: Int?
            if let a = g(1) { y = Int(a); mo = g(2).flatMap(Int.init); d = g(3).flatMap(Int.init) }
            else if let a = g(4) { d = Int(a); mo = g(5).flatMap(Int.init); y = g(6).flatMap(Int.init) }
            else if let a = g(7) { d = Int(a); mo = g(8).flatMap(month); y = g(9).flatMap(Int.init) }
            else if let a = g(10) { mo = month(a); d = g(11).flatMap(Int.init); y = g(12).flatMap(Int.init) }
            guard var year = y, let mo, let d else { return nil }
            if year < 100 { year += 2000 }
            let c = DateComponents(year: year, month: mo, day: d)
            guard (2000...2100).contains(year), c.isValidDate(in: nlCalendar) else { return nil }
            return nlCalendar.date(from: c)?.startOfDay
        }
    }

    // MARK: Bedragen

    /// Alle bedragen op een regel: 42,86 · 1.234,56 · 1,234.56. Percentages (21,00%) tellen niet mee.
    static func amounts(in s: String) -> [Decimal] {
        matches(#"(?<![\d.,A-Za-z])(-?(?:\d{1,3}(?:\.\d{3})+,\d{2}|\d{1,3}(?:,\d{3})+\.\d{2}|\d+[.,]\d{2}))(?![\d%]|[.,\-/]\d| ?%)"#, in: s).compactMap { raw in
            let digits = raw.filter { $0.isNumber || $0 == "-" }
            return Decimal(string: digits).map { $0 / 100 }
        }
    }

    /// Totaal inclusief btw. Eerst labels die zeker het eindbedrag zijn, dan een gewone ‘Totaal’-regel.
    var total: Decimal? {
        let never = #"(?i)sub-?\s?tota|\bexcl"#
        let sure = #"(?i)\bte (?:betalen|voldoen)\b|\b(?:amount|total|balance) due\b|\bfactuurbedrag\b|\bnotabedrag\b|\btota.*\bincl|\bincl.*\btota|\bbedrag incl"#
        let plain = #"(?i)\btotaal(?:bedrag)?\b|\btotal\b"#
        let vatOnly = #"|\btota(?:al|l) (?:btw|vat|korting)\b"#
        let last = #"(?i)\bincassobedrag\b"#
        return amount(label: sure, excluding: never) ?? amount(label: plain, excluding: never + vatOnly)
            ?? amount(label: last, excluding: never)
    }

    private func amount(label: String, excluding: String) -> Decimal? {
        labelled(label, excluding: excluding).flatMap(\.amounts).filter { $0 != 0 }.max { abs($0) < abs($1) }
    }

    /// Regels met dit label en hun bedragen; staat er geen bedrag op de regel, dan dat op een volgende regel met alleen bedragen.
    private func labelled(_ label: String, excluding: String) -> [(line: String, amounts: [Decimal])] {
        lines.enumerated().compactMap { i, line in
            guard line.range(of: label, options: .regularExpression) != nil,
                  line.range(of: excluding, options: .regularExpression) == nil else { return nil }
            let own = Self.amounts(in: line)
            if !own.isEmpty { return (line, own) }
            guard i + 1 < lines.count else { return nil }
            let next = lines[i + 1]
            let onlyAmount = next.range(of: #"^(?:€|¬|EUR|[\d.,\- ])+$"#, options: .regularExpression) != nil
            let found = onlyAmount ? Self.amounts(in: next) : []
            return found.isEmpty ? nil : (line, found)
        }
    }

    /// Btw-bedrag. Alleen als het bij het totaal kan passen (hoogstens 21/121 deel).
    func vat(total: Decimal?) -> Decimal? {
        let rows = labelled(#"(?i)\b(?:btw|vat|omzetbelasting)\b"#, excluding: #"(?i)\bincl|\bexcl|btw[ -]?(?:nummer|nr|id)"#)
        var result: Decimal?
        if let sum = rows.first(where: { $0.line.range(of: #"(?i)\btota"#, options: .regularExpression) != nil })?.amounts.last {
            result = sum
        } else {
            // Per tarief (21% en 9%) optellen; een herhaalde regel telt één keer
            var seen = Set<Decimal>()
            for r in rows { if let a = r.amounts.last, a != 0 { seen.insert(a) } }
            if !seen.isEmpty { result = seen.reduce(0, +) }
        }
        guard let v = result, v != 0 else { return nil }
        if let total, abs(v) > abs(total) * 21 / 121 + Decimal(string: "0.05")! { return nil }
        return v
    }

    // MARK: Leverancier

    /// `known`: eerder ingevoerde leveranciers (dan komt dezelfde schrijfwijze terug).
    /// `own`: namen, website en e-mail van de gebruiker zelf; die staan ook op de factuur.
    func supplier(known: [String] = [], own: [String] = []) -> String? {
        let ownNames = own.map { $0.lowercased() }.filter { $0.count >= 3 }
        func isOwn(_ s: String) -> Bool { ownNames.contains { s.lowercased().contains($0) || $0.contains(s.lowercased()) } }
        func useKnown(_ s: String) -> String {
            known.filter { $0.count >= 3 && Self.containsWord($0, in: s) }.max { $0.count < $1.count } ?? s
        }

        // 1. Bedrijfsnaam met rechtsvorm; de meest genoemde wint (staat vaak ook in de voettekst)
        let word = #"[\p{Lu}][\p{L}\d&'’\-]*"#
        let name = word + "(?: (?:" + word + "|en|van|de|der|den|voor|het|&)){0,5}"
        let pattern = "(?<![\\p{L}\\d])(" + name + #" (?:B\.? ?V|N\.? ?V|C\.? ?V|V\.? ?O\.? ?F|U\.? ?A|GmbH|Ltd|Limited|Inc)(?![\p{L}\d])\.?)|(?<!\p{L})((?:Stichting|Vereniging|Coöperatie) "# + name + ")"
        var counts: [(name: String, n: Int)] = []
        for line in lines {
            for m in Self.matches(pattern, in: line) where !isOwn(m) {
                if let i = counts.firstIndex(where: { $0.name == m }) { counts[i].n += 1 } else { counts.append((m, 1)) }
            }
        }
        if let top = counts.map(\.n).max(), let best = counts.first(where: { $0.n == top }) { return useKnown(best.name) }

        // 2. Bekende leverancier bovenaan de factuur
        let head = lines.prefix(15)
        if let k = known.filter({ k in k.count >= 3 && !isOwn(k) && head.contains { Self.containsWord(k, in: $0) } }).max(by: { $0.count < $1.count }) { return k }

        // 3. Website of e-mailadres; liefst zoals de naam bovenaan geschreven staat
        let mailHosts = ["gmail", "outlook", "hotmail", "live", "icloud", "ziggo", "kpnmail", "xs4all", "planet"]
        for line in lines {
            for host in Self.matches(#"(?i)(?:www\.|@|https?://)(?:[a-z0-9\-]+\.)*?([a-z0-9\-]{2,})\.(?:nl|com|eu|org|net|be|de|io)\b"#, in: line)
            where !mailHosts.contains(host.lowercased()) && !own.contains(where: { $0.lowercased().contains(host.lowercased()) }) {
                let plain = host.lowercased().replacingOccurrences(of: "-", with: "")
                let written = head.first { l in
                    l.count <= 40 && !l.contains("@") && !l.lowercased().contains("www.")
                        && l.lowercased().filter { $0.isLetter || $0.isNumber }.contains(plain) && !isOwn(l)
                }
                return written ?? host.prefix(1).uppercased() + host.dropFirst()
            }
        }

        // 4. Eerste regel die op een naam lijkt
        let skip = ["factuur", "invoice", "rekening", "nota", "pagina", "page", "datum", "date", "aan:", "to:", "t.a.v", "persoonlijk", "kenmerk"]
        return lines.prefix(12).first { l in
            (3...60).contains(l.count) && l.contains(where: \.isLetter) && !isOwn(l)
                && !skip.contains { l.lowercased().hasPrefix($0) }
                && l.filter(\.isNumber).count < 3
        }
    }

    // MARK: Hulp

    private static func containsWord(_ word: String, in s: String) -> Bool {
        s.range(of: #"(?i)(?<![\p{L}\d])"# + NSRegularExpression.escapedPattern(for: word) + #"(?![\p{L}\d])"#, options: .regularExpression) != nil
    }

    /// Alle treffers: de eerste gevulde groep, of de hele treffer als er geen groepen zijn.
    private static func matches(_ pattern: String, in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            let r = (1..<max(1, m.numberOfRanges)).map { m.range(at: $0) }.first { $0.location != NSNotFound } ?? m.range
            return ns.substring(with: r)
        }
    }
}
