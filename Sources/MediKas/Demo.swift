import SwiftUI
import Foundation
import AppKit

/// `MediKas --demo-pdf <pad> [regels]` maakt een voorbeeldfactuur met verzonnen gegevens (om de opmaak te testen).
enum Demo {
    @MainActor static func runIfRequested() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--selftest-storage"), i + 1 < args.count { selfTestStorage(URL(fileURLWithPath: args[i + 1])) }
        if let i = args.firstIndex(of: "--selftest-backup"), i + 1 < args.count { selfTestBackup(URL(fileURLWithPath: args[i + 1])) }
        if args.contains("--selftest-clients") { selfTestClients() }
        if let i = args.firstIndex(of: "--render-previews"), i + 1 < args.count { renderPreviews(to: URL(fileURLWithPath: args[i + 1])) }
        if let i = args.firstIndex(of: "--snapshot-window"), i + 1 < args.count { snapshotWindow(to: URL(fileURLWithPath: args[i + 1])) }
        if let i = args.firstIndex(of: "--render-finance"), i + 1 < args.count { renderFinance(to: URL(fileURLWithPath: args[i + 1])) }
        if args.contains("--selftest-targets") { selfTestTargets() }
        if args.contains("--selftest-expenses") { selfTestExpenses() }
        if args.contains("--selftest-invoice-text") { selfTestInvoiceText() }
        if let i = args.firstIndex(of: "--read-expense"), i + 1 < args.count {
            print(ExpensePDFInfo.read(URL(fileURLWithPath: args[i + 1]))); exit(0)
        }
        if args.contains("--selftest-clicks") { selfTestClicks() }
        if args.contains("--selftest-keyboard") { selfTestKeyboard() }
        if args.contains("--selftest-filters") { selfTestFilters() }
        if args.contains("--selftest-dates") {
            for t in ["01-10-2026", "1-10-26", "1/10/2026", "01102026", "011026", "31-02-2026", "1-13-2026", "abc", "5.3.2027"] {
                print("\(t) → \(DateField.parse(t).map { Fmt.short.string(from: $0) } ?? "ongeldig")")
            }
            exit(0)
        }
        if args.contains("--selftest-archive-month") { selfTestArchiveMonth() }
        if args.contains("--dump-views") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                guard let w = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 600 }),
                      let root = w.contentView?.superview else { exit(1) }
                print("venster: \(w.frame.size) stijl fullSizeContentView=\(w.styleMask.contains(.fullSizeContentView)) toolbarStyle=\(w.toolbarStyle.rawValue) titlebarSeparator=\(w.titlebarSeparatorStyle.rawValue)")
                func walk(_ v: NSView, _ depth: Int) {
                    let name = String(describing: type(of: v))
                    let f = v.convert(v.bounds, to: nil)
                    if depth < 9 && (name.contains("Split") || name.contains("Titlebar") || name.contains("Toolbar") || name.contains("Divider") || name.contains("Separator") || name.contains("Effect")) {
                        var extra = ""
                        if let sv = v as? NSSplitView { extra = " divider=\(sv.dividerStyle.rawValue) thickness=\(sv.dividerThickness) vertical=\(sv.isVertical)" }
                        print(String(repeating: "  ", count: depth) + "\(name) x=\(Int(f.minX)) y=\(Int(f.minY)) w=\(Int(f.width)) h=\(Int(f.height))\(extra)")
                    }
                    for c in v.subviews { walk(c, depth + 1) }
                }
                walk(root, 0)
                exit(0)
            }
        }
        if let i = args.firstIndex(of: "--selftest-correction"), i + 1 < args.count { selfTestCorrection(pdfDir: args[i + 1]) }
        if args.contains("--selftest-import") { selfTestImport() }
        if args.contains("--selftest-email") { selfTestEmail() }
        guard let i = args.firstIndex(of: "--demo-pdf"), i + 1 < args.count else { return }
        let count = (i + 2 < args.count ? Int(args[i + 2]) : nil) ?? 12

        var s = BusinessSettings()
        s.ownerName = "Dr. Voorbeeld"
        s.tradeName = "Voorbeeldpraktijk"
        s.address = "Voorbeeldstraat 1"
        s.postalCode = "1234 AB"
        s.city = "Ergens"
        s.email = "info@voorbeeld.nl"
        s.kvk = "12345678"
        s.agb = "01012345"
        s.iban = "NL00 BANK 0123 4567 89"
        s.defaultHourlyRate = 95

        var c = Client()
        c.name = "Huisartsenpraktijk De Linde"
        c.contactPerson = "Praktijkmanager"
        c.address = "Lindelaan 10"
        c.postalCode = "5678 CD"
        c.city = "Dorp"

        var inv = Invoice()
        inv.number = "2026-007"
        inv.billTo = c
        inv.kmRate = Decimal(string: "0.23")!
        inv.isSent = true
        var day = nlCalendar.date(from: DateComponents(year: 2026, month: 10, day: 1))!
        for n in 0..<count {
            while nlCalendar.isDateInWeekend(day) { day = day.adding(days: 1) }
            var l = WorkLine()
            l.date = day
            l.description = n % 5 == 4 ? "Avonddienst huisartsenpost" : "Waarneming spreekuur"
            l.hours = n % 3 == 0 ? Decimal(string: "8.5")! : 8
            l.hourlyRate = n % 5 == 4 ? 110 : 95
            l.commuteKm = 42
            l.visitKm = Decimal(n % 4 * 7)
            inv.lines.append(l)
            day = day.adding(days: 1)
        }
        inv.date = day
        inv.dueDate = day.adding(days: 30)

        // Optioneel voor testen: huisstijl (JSON), logo en patroon via omgevingsvariabelen
        let env = ProcessInfo.processInfo.environment
        if let path = env["MEDIKAS_DEMO_STYLE"], let d = try? Data(contentsOf: URL(fileURLWithPath: path)),
           let style = try? JSONDecoder().decode(InvoiceStyle.self, from: d) { s.style = style }
        if let fonts = env["MEDIKAS_DEMO_FONTS"] {
            BrandFonts.register(((try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: fonts), includingPropertiesForKeys: nil)) ?? []))
        }
        let logo = env["MEDIKAS_DEMO_LOGO"].flatMap { NSImage(contentsOfFile: $0) }.map(Store.trimmed)
        let pattern = env["MEDIKAS_DEMO_PATTERN"].flatMap { NSImage(contentsOfFile: $0) }.map(Store.trimmed)
        inv.reference = env["MEDIKAS_DEMO_STYLE"] == nil ? "" : "Voorbeeld"
        if let data = InvoicePDF.data(for: inv, settings: s, brand: Brand(style: s.style, logo: logo, patternImage: pattern)) {
            try? data.write(to: URL(fileURLWithPath: args[i + 1]))
            print("PDF geschreven: \(args[i + 1]) — totaal \(inv.total.euro)")
        }
        exit(0)
    }

    /// Verzonnen testgegevens (alleen met --seed-demo in een lege map).
    static func sampleData() -> AppData {
        var d = AppData()
        d.settings.ownerName = "Dr. Voorbeeld"
        d.settings.iban = "NL00 BANK 0123 4567 89"
        d.settings.defaultHourlyRate = 95
        let names = ["Huisartsenpraktijk De Linde", "Gezondheidscentrum Noord", "Praktijk Aan de Dijk"]
        d.clients = names.enumerated().map { i, n in
            var c = Client(); c.name = n; c.city = ["Dorp", "Stad", "Polder"][i]; c.commuteKm = Decimal([42, 18, 64][i]); return c
        }
        var number = 0
        for monthOffset in 0..<14 {
            let start = nlCalendar.date(byAdding: .month, value: monthOffset - 13, to: nlCalendar.date(from: DateComponents(year: Date().year, month: Date().month, day: 1))!)!
            let client = d.clients[monthOffset % 3]
            var inv = Invoice()
            inv.clientID = client.id; inv.billTo = client; inv.kmRate = Decimal(string: "0.23")!
            var day = start
            for n in 0..<(6 + monthOffset % 7) {
                while nlCalendar.isDateInWeekend(day) { day = day.adding(days: 1) }
                var l = WorkLine(); l.date = day; l.hours = n % 3 == 0 ? 9 : 8; l.hourlyRate = 95
                l.commuteKm = client.commuteKm; l.visitKm = Decimal(n % 4 * 6)
                inv.lines.append(l); day = day.adding(days: 2)
            }
            number = start.month == 1 ? 1 : number + 1
            inv.number = "\(start.year)-" + String(format: "%03d", number)
            inv.date = nlCalendar.date(byAdding: .month, value: 1, to: start)!.adding(days: 1)
            inv.dueDate = inv.date.adding(days: 30)
            inv.isSent = monthOffset < 13
            if monthOffset < 11 { inv.payments = [Payment(date: inv.date.adding(days: 12 + monthOffset % 9), amount: inv.total)] }
            if monthOffset == 11 { inv.payments = [Payment(date: inv.date.adding(days: 10), amount: 500, note: "Deelbetaling")] }
            d.invoices.append(inv)
        }
        return d
    }

    /// Voorbeeldgegevens voor spoedposten, aankoopfacturen en een target (bovenop sampleData).
    static func addFinanceSamples(_ d: inout AppData) {
        var post = Client(); post.kind = .spoedpost; post.name = "Huisartsenpost Regio"; post.city = "Stad"; post.commuteKm = 30
        d.clients.append(post)
        for monthOffset in 0..<12 {
            let start = nlCalendar.date(byAdding: .month, value: monthOffset - 11, to: nlCalendar.date(from: DateComponents(year: Date().year, month: Date().month, day: 1))!)!
            var inv = Invoice()
            inv.clientID = post.id; inv.billTo = post; inv.kmRate = Decimal(string: "0.23")!; inv.isImported = true; inv.isSent = true
            for n in 0..<(2 + monthOffset % 3) {
                var l = WorkLine(); l.date = start.adding(days: 3 + n * 7); l.hours = 8; l.hourlyRate = 110; l.commuteKm = 30
                inv.lines.append(l)
            }
            inv.number = "HAP-\(start.year)-\(start.month)"
            inv.date = start.adding(days: 27); inv.dueDate = inv.date.adding(days: 30)
            if monthOffset < 10 { inv.payments = [Payment(date: inv.date.adding(days: 20), amount: inv.total)] }
            d.invoices.append(inv)
        }
        let samples: [(String, ExpenseCategory, Decimal, Int)] = [
            ("VvAA", .verzekeringen, 1240, 1), ("KNMG", .lidmaatschappen, 485, 1), ("LHV", .lidmaatschappen, 620, 2),
            ("NHG Nascholing", .nascholing, 395, 3), ("Medische Groothandel", .materiaal, 212.5, 4), ("KPN", .telefoon, 45, 0),
            ("Boekhouder", .advies, 650, 5), ("Apple", .kantoor, 1299, 6), ("NS", .vervoer, 86.4, 2),
        ]
        for (i, (name, cat, amount, back)) in samples.enumerated() {
            var e = Expense(); e.supplier = name; e.category = cat; e.amount = amount; e.vat = (amount * 21 / 121).rounded()
            e.date = nlCalendar.date(byAdding: .month, value: -back, to: Date())!.adding(days: -i).startOfDay
            e.paidDate = e.date; e.description = cat.rawValue
            e.needsReview = i == 4
            d.expenses.append(e)
        }
        var t = YearTarget(year: Date().year, amount: 120_000)
        t.monthOverrides[7] = 4_000   // verlof in juli
        d.targets = [t]
    }

    /// Rendert de schermen voor uitgaven, spoedposten, targets en statistieken.
    @MainActor static func renderFinance(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = Store(loadAsync: false)
        var d = sampleData(); addFinanceSamples(&d)
        store.data = d
        func shot<V: View>(_ name: String, _ view: V, size: CGSize, dark: Bool) {
            let host = NSHostingView(rootView: view.environmentObject(store).environment(\.locale, nl))
            host.frame = CGRect(origin: .zero, size: size)
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            window.appearance = host.appearance
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
        }
        shot("statistieken", StatsView(), size: CGSize(width: 1180, height: 2100), dark: false)
        shot("statistieken-donker", StatsView(), size: CGSize(width: 1180, height: 2100), dark: true)
        shot("uitgaven", ExpensesView(), size: CGSize(width: 1180, height: 900), dark: false)
        shot("uitgave-editor", ExpenseEditorView(draft: store.data.expenses[4], isNew: false), size: CGSize(width: 720, height: 760), dark: false)
        shot("spoedposten", ClientsOverview(kind: .spoedpost), size: CGSize(width: 1100, height: 500), dark: false)
        shot("targets", TargetsSheet(year: Date().year), size: CGSize(width: 720, height: 680), dark: false)
        exit(0)
    }

    /// Test van aankoopfacturen importeren, verplaatsen en verwijderen (met MEDIKAS_DATA_DIR naar een lege testmap).
    @MainActor static func selfTestExpenses() {
        let fm = FileManager.default
        let store = Store(loadAsync: false)
        store.data = sampleData()
        let tmp = fm.temporaryDirectory.appendingPathComponent("medikas-exp-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        var urls: [URL] = []
        for (i, inv) in store.data.invoices.prefix(2).enumerated() {
            let url = tmp.appendingPathComponent("aankoop\(i).pdf")
            try? InvoicePDF.data(for: inv, settings: store.data.settings, brand: store.brand)?.write(to: url)
            urls.append(url)
        }
        store.importExpenses(urls)
        let files = { (fm.enumerator(atPath: store.expensesFolder.path)?.allObjects as? [String] ?? []).filter { $0.hasSuffix(".pdf") }.sorted() }
        print("geïmporteerd: \(store.data.expenses.count), te controleren: \(store.data.expenses.filter(\.needsReview).count), bestanden: \(files())")
        for e in store.data.expenses { print("  \(e.supplier) | \(e.number) | \(e.date.short) | \(e.amount.euro)") }
        var e = store.data.expenses[0]
        e.supplier = "VvAA"; e.date = nlCalendar.date(from: DateComponents(year: 2024, month: 3, day: 5))!
        store.save(e)
        print("na wijzigen: \(store.data.expenses[0].archivedFile ?? "-"), review: \(store.data.expenses[0].needsReview), bestanden: \(files())")
        store.delete(store.data.expenses[1])
        print("na verwijderen: \(files())")
        exit(0)
    }

    /// Herkenning van aankoopfacturen in verschillende opmaken (alle gegevens verzonnen).
    static func selfTestInvoiceText() {
        typealias Case = (name: String, text: String, supplier: String?, number: String?, date: String?, total: String?, vat: String?)
        let cases: [Case] = [
            ("verzekeraar: tabel, ¬ als euroteken", """
            \u{FFFC}
            PolisPolis
            Nederland C.V.
            PERSOONLIJK
            Praktijk Voorbeeld
            1234 AB DORP
            IBAN NL00BANK0123456789BIC BANKNL2U
            BTWnr NL000000000B01
            FACTUUR
            Datum 22 oktober 2026
            Kenmerk 1000444
            Hierbij ontvangt u de nota. Het door u te betalen bedrag
            wordt rond 25 oktober 2026 afgeschreven van uw rekeningnummer NL00BANK******0000.
            Factuurnr. Soort verzekering Boekdatum Incassobedrag
            95000482 Beroeps-/bedrijfsaanspr. 21-10-2026 ¬ 42,86
            Van 01-11-2026 tot 01-12-2026
            Polisnummer : MM000411783 (P344)
            Administratiekosten: EUR 2,09
            Assurantiebelasting: ¬ 7,44
            Door u te betalen ¬ 42,86
            Polis Nederland C.V. is geregistreerd onder nummer 12000000. Polis Nederland C.V. is gevestigd in Stad
            relatienummer/factuurnummer bij uw betaling te vermelden.
            """, "Polis Nederland C.V.", "95000482", "22-10-2026", "42.86", nil),
            ("labels met dubbele punt", """
            Kantoorshop B.V.
            Factuurnummer: F2026-0193
            Factuurdatum: 03-02-2026
            Vervaldatum: 05-03-2026
            Subtotaal € 1.000,00
            BTW 21% € 210,00
            Totaal incl. btw € 1.210,00
            """, "Kantoorshop B.V.", "F2026-0193", "03-02-2026", "1210", "210"),
            ("tabelkop met klantnummer en datum ervoor", """
            De Medische Groothandel BV
            Klantnummer Factuurdatum Factuurnummer Vervaldatum
            88123 14-05-2026 700451 13-06-2026
            Totaal excl. btw 100,00
            Totaal btw 21,00
            Te betalen 121,00
            """, "De Medische Groothandel BV", "700451", "14-05-2026", "121", "21"),
            ("labels en waarden in aparte kolommen", """
            www.telefoonbedrijf.nl
            Factuurnummer
            Factuurdatum
            Vervaldatum
            TB-40012
            1 mrt. 2026
            15 mrt. 2026
            Totaalbedrag
            € 45,00
            """, "Telefoonbedrijf", "TB-40012", "01-03-2026", "45", nil),
            ("Engels", """
            Software Company Ltd.
            Invoice number INV-22871
            Date of issue October 5, 2026
            Date due November 4, 2026
            Subtotal €1,000.00
            VAT 21% €210.00
            Amount due €1,210.00
            """, "Software Company Ltd.", "INV-22871", "05-10-2026", "1210", "210"),
            ("twee btw-tarieven, eigen naam op de factuur", """
            Praktijk Voorbeeld B.V.
            Stichting Nascholing Huisartsen
            Factuur 2026-77
            Datum: 2026-04-09
            9% btw over 100,00 9,00
            21% btw over 200,00 42,00
            Totaal 351,00
            """, "Stichting Nascholing Huisartsen", "2026-77", "09-04-2026", "351", "51"),
            ("niets te vinden: leeg laten", "Bedankt voor uw bestelling", nil, nil, nil, nil, nil),
        ]
        var failed = 0
        for c in cases {
            let r = ExpensePDFInfo.parse(c.text, own: ["Praktijk Voorbeeld"])
            func check(_ field: String, _ got: String?, _ want: String?) {
                if got != want { failed += 1; print("FOUT \(c.name) – \(field): \(got ?? "leeg") (verwacht \(want ?? "leeg"))") }
            }
            if c.supplier != nil { check("leverancier", r.supplier, c.supplier) }
            check("nummer", r.number, c.number)
            check("datum", r.date?.short, c.date)
            check("totaal", r.total.map { "\($0)" }, c.total)
            check("btw", r.vat.map { "\($0)" }, c.vat)
        }
        let again = ExpensePDFInfo.parse(cases[0].text, known: ["Polis"]).supplier
        if again != "Polis" { failed += 1; print("FOUT bekende leverancier: \(again ?? "leeg")") }
        print(failed == 0 ? "alle \(cases.count) facturen goed" : "\(failed) fouten")
        exit(failed == 0 ? 0 : 1)
    }

    @MainActor static func selfTestTargets() {
        var t = YearTarget(year: 2026, amount: 120_000)
        print("gelijk: \(t.month(1)) … som \(t.months.values.reduce(0, +))")
        t.monthOverrides[7] = 0
        print("juli verlof: juli \(t.month(7)), jan \(t.month(1)), som \(t.months.values.reduce(0, +))")
        t.monthOverrides[8] = 200_000
        print("overboekt: \(t.isOverbooked), jan \(t.month(1))")
        var u = YearTarget(year: 2026, amount: 100_000)
        print("afronding: \((1...12).map { u.month($0) }), som \(u.months.values.reduce(0, +))")
        u.amount = 0
        exit(0)
    }

    /// Test van verhuizen + archiveren (gebruik met MEDIKAS_DATA_DIR naar een lege testmap).
    @MainActor static func selfTestStorage(_ target: URL) {
        let fm = FileManager.default
        let store = Store(loadAsync: false)
        store.data = sampleData()
        store.saveNow()
        store.archiveMissing()
        let archived = store.data.invoices.filter { store.archivedURL($0) != nil }.count
        print("gearchiveerd: \(archived) van \(store.data.invoices.filter(\.isSent).count) verstuurd")
        if let inv = store.data.invoices.first(where: \.isSent) {
            store.delete(inv)
            let moved = (try? fm.contentsOfDirectory(atPath: store.archiveFolder.appendingPathComponent("Verwijderd").path)) ?? []
            print("na verwijderen in Verwijderd: \(moved)")
        }
        let count = store.data.invoices.count
        store.changeFolder(to: target)
        print("nieuwe map: \(store.folder.path), facturen: \(store.data.invoices.count) (verwacht \(count)), onbereikbaar: \(store.unavailableReason ?? "nee")")
        let pdfs = fm.enumerator(atPath: target.appendingPathComponent("Facturen").path)?.allObjects.compactMap { $0 as? String }.filter { $0.hasSuffix(".pdf") } ?? []
        print("PDF's in nieuwe map: \(pdfs.count), backups: \((try? fm.contentsOfDirectory(atPath: target.appendingPathComponent("Backups").path))?.count ?? 0)")
        exit(0)
    }

    /// Test van zip-back-up en opruimen (gebruik met MEDIKAS_DATA_DIR naar een lege testmap).
    @MainActor static func selfTestBackup(_ dest: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let store = Store(loadAsync: false)
        store.data = sampleData()
        store.saveNow()
        store.archiveMissing()
        let zip = dest.appendingPathComponent("MediKas-backup-2026-11-16-1200.zip")
        do { try Store.zip(store.folder, to: zip) } catch { print("zip mislukt: \(error)"); exit(1) }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); p.arguments = ["-l", zip.path]
        try? p.run(); p.waitUntilExit()
        // Opruimen: 60 dagelijkse nep-back-ups over 3 maanden
        for d in 0..<60 {
            let date = nlCalendar.date(byAdding: .day, value: -d, to: Date())!
            fm.createFile(atPath: dest.appendingPathComponent("MediKas-backup-\(Fmt.file.string(from: date))-0900.zip").path, contents: Data())
        }
        Store.pruneZips(in: dest)
        let left = ((try? fm.contentsOfDirectory(atPath: dest.path)) ?? []).filter { $0.hasSuffix(".zip") }.sorted()
        print("na opruimen: \(left.count) zips; oudste: \(left.first ?? "-")")
        exit(0)
    }

    /// Test van praktijk verwijderen (gebruik met MEDIKAS_DATA_DIR naar een lege testmap).
    @MainActor static func selfTestClients() {
        setvbuf(stdout, nil, _IONBF, 0)
        let store = Store(loadAsync: false)
        store.data = sampleData()
        store.data.settings.defaultHourlyRate = 97
        let undo = UndoManager(); undo.groupsByEvent = false
        store.undoManager = undo

        func describe(_ r: Store.ClientRemoval) -> String {
            switch r { case .delete: "verwijderen"; case .deleteWithConcepts(let n): "verwijderen + \(n) concept(en)"; case .archiveOnly(let n): "alleen archiveren (\(n) verstuurd)" }
        }
        // 1. Verkeerd toegevoegd, geen facturen
        undo.beginUndoGrouping()
        let fresh = store.addClient()
        undo.endUndoGrouping()
        print("nieuw: uurtarief \(fresh.hourlyRate) (verwacht 97), km \(fresh.kmRate) → \(describe(store.removal(for: fresh)))")
        undo.beginUndoGrouping(); store.deleteClient(fresh); undo.endUndoGrouping()
        print("  na verwijderen nog aanwezig: \(store.client(fresh.id) != nil)")
        undo.undo()
        print("  na ⌘Z terug: \(store.client(fresh.id) != nil)")

        // 2. Alleen een concept
        var concept = store.makeInvoice(for: fresh); concept.isSent = false
        store.data.invoices.append(concept)
        print("met concept → \(describe(store.removal(for: fresh)))")
        undo.beginUndoGrouping(); store.deleteClient(fresh); undo.endUndoGrouping()
        print("  praktijk weg: \(store.client(fresh.id) == nil), concept weg: \(!store.data.invoices.contains { $0.id == concept.id })")

        // 3. Met verstuurde facturen
        let used = store.data.clients[0]
        print("met facturen → \(describe(store.removal(for: used)))")
        undo.beginUndoGrouping(); store.deleteClient(used); undo.endUndoGrouping()
        print("  nog aanwezig: \(store.client(used.id) != nil), gearchiveerd: \(store.client(used.id)?.archived == true), facturen intact: \(store.invoiceCount(for: used))")
        exit(0)
    }

    /// Rendert schermen buiten beeld naar PNG (om het ontwerp te controleren zonder schermopname).
    @MainActor static func renderPreviews(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = Store(loadAsync: false)
        store.data = sampleData()
        store.data.settings.ownerName = "Dr. Voorbeeld"
        let theme = Theme.shared
        let original = theme.accentChoice
        func shot<V: View>(_ name: String, _ view: V, size: CGSize, dark: Bool) {
            let host = NSHostingView(rootView: view.environmentObject(store).environment(\.locale, nl))
            host.frame = CGRect(origin: .zero, size: size)
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            window.appearance = host.appearance
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
        }
        let big = CGSize(width: 1180, height: 1000)
        shot("overzicht-licht", DashboardView(), size: big, dark: false)
        shot("overzicht-donker", DashboardView(), size: big, dark: true)
        shot("statistieken-licht", StatsView(), size: CGSize(width: 1180, height: 1500), dark: false)
        shot("editor-licht", InvoiceEditorView(draft: store.data.invoices[3], isNew: false), size: CGSize(width: 1080, height: 1500), dark: false)
        shot("instellingen-weergave", AppearanceSettingsTab(), size: CGSize(width: 660, height: 640), dark: false)
        shot("instellingen-facturatie", InvoicingSettingsTab(), size: CGSize(width: 660, height: 640), dark: false)
        shot("instellingen-facturatie-donker", InvoicingSettingsTab(), size: CGSize(width: 660, height: 640), dark: true)
        do {
            let env = ProcessInfo.processInfo.environment
            if let path = env["MEDIKAS_DEMO_STYLE"], let d = try? Data(contentsOf: URL(fileURLWithPath: path)),
               let st = try? JSONDecoder().decode(InvoiceStyle.self, from: d) { store.data.settings.style = st }
            store.logo = env["MEDIKAS_DEMO_LOGO"].flatMap { NSImage(contentsOfFile: $0) }
            store.patternImage = env["MEDIKAS_DEMO_PATTERN"].flatMap { NSImage(contentsOfFile: $0) }
            store.data.settings.iban = "NL00 BANK 0123 4567 89"; store.data.settings.kvk = "12345678"
            shot("huisstijl", BrandSettingsTab(), size: CGSize(width: 1060, height: 780), dark: false)
        }
        store.data.invoices[2].memo = "Herinnering gestuurd op 3 december"
        shot("facturen-licht", InvoicesView(), size: CGSize(width: 1180, height: 900), dark: false)
        shot("betalingen-licht", PaymentsView(), size: CGSize(width: 1180, height: 1000), dark: false)
        shot("praktijken-overzicht", ClientsOverview(kind: .praktijk), size: CGSize(width: 1100, height: 600), dark: false)
        shot("praktijk-licht", ClientPage(clientID: store.data.clients[0].id), size: CGSize(width: 1100, height: 1500), dark: false)
        shot("editor-donker", InvoiceEditorView(draft: store.data.invoices[3], isNew: false), size: CGSize(width: 1080, height: 900), dark: true)
        shot("correctie-venster", CorrectionSheet(invoice: store.data.invoices[3]) { _ in }, size: CGSize(width: 540, height: 560), dark: false)
        if let open = store.data.invoices.first(where: { $0.status() == .open }) {
            store.correct(open, reissue: true)
            shot("editor-gecrediteerd", InvoiceEditorView(draft: store.invoice(open.id)!, isNew: false), size: CGSize(width: 1080, height: 700), dark: false)
        }
        // Importeren: een bestaande PDF (hier zelf gemaakt) met één werkdag te weinig → waarschuwing
        do {
            let src = FileManager.default.temporaryDirectory.appendingPathComponent("Factuur 2024-042.pdf")
            var foreign = store.makeInvoice(for: store.activeClients.first)
            foreign.number = "2024-042"
            foreign.lines = (0..<3).map { d in var l = WorkLine(); l.date = Date().adding(days: -d); l.hours = 9; l.hourlyRate = 95; l.commuteKm = 40; return l }
            try? InvoicePDF.data(for: foreign, store: store)?.write(to: src)
            var imp = store.makeImportedInvoice(for: store.activeClients.first, pdf: src)
            imp.lines = Array(foreign.lines.prefix(2))
            shot("editor-import", InvoiceEditorView(draft: imp, isNew: true), size: CGSize(width: 1080, height: 1100), dark: false)
        }
        theme.accentChoice = .blauw
        shot("overzicht-blauw", DashboardView(), size: big, dark: false)
        theme.accentChoice = original
        print("klaar: \(dir.path)")
        exit(0)
    }

    /// Legt het échte app-venster vast per onderdeel (in het eigen proces, geen schermopname nodig).
    @MainActor static func snapshotWindow(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let items = SidebarItem.allCases
        func capture(_ index: Int) {
            guard index < items.count else {
                // Extra: een praktijkpagina
                Store.current?.sidebar = .praktijken
                DispatchQueue.main.async { Store.current?.selectedClientID = Store.current?.activeClients.first?.id }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 600 }),
                       let view = window.contentView?.superview ?? window.contentView,
                       let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                        view.cacheDisplay(in: view.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("venster-Praktijk.png"))
                    }
                    print("klaar"); exit(0)
                }
                return
            }
            Store.current?.sidebar = items[index]
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first(where: { $0.frame.width > 600 })?.makeKeyAndOrderFront(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && $0.frame.width > 600 }),
                   // Hele venster incl. titelbalk en werkbalk
                   let view = window.contentView?.superview ?? window.contentView,
                   let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: dir.appendingPathComponent("venster-\(items[index].rawValue).png"))
                }
                capture(index + 1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { capture(0) }
    }

    /// Stuurt echte muisklikken naar het eigen venster (Facturen) en controleert de reactie.
    @MainActor static func selfTestClicks() {
        setvbuf(stdout, nil, _IONBF, 0)
        func click(_ window: NSWindow, x: CGFloat, yFromTop: CGFloat) {
            let h = window.contentView?.bounds.height ?? 0
            let p = NSPoint(x: x, y: h - yFromTop)
            func event(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            }
            // Muis-omhoog vooraf in de wachtrij: lijsten volgen de muis tot die loslaat.
            if let up = event(.leftMouseUp) { NSApp.postEvent(up, atStart: false) }
            if let down = event(.leftMouseDown) { window.sendEvent(down) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard let store = Store.current,
                  let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 600 }) else { print("geen venster"); exit(1) }
            store.sidebar = .overzicht
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            print("TEST: venster actief: \(window.isKeyWindow), app actief: \(NSApp.isActive)")
            // Controle: klik in de zijbalk op "Betalingen", daarna op "Facturen"
            click(window, x: 60, yFromTop: 128)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            print("TEST: klik op zijbalk Betalingen → pagina: \(store.sidebar?.rawValue ?? "-")")
            click(window, x: 60, yFromTop: 100)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            print("TEST: klik op zijbalk Facturen → pagina: \(store.sidebar?.rawValue ?? "-")")
            if let dir = ProcessInfo.processInfo.environment["MEDIKAS_TEST_SHOT"], let view = window.contentView,
               let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/na-zijbalkklik.png"))
            }
            if store.sidebar != .facturen { store.sidebar = .facturen }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                // Eerste rij: datumkolom (opent factuur)
                click(window, x: 520, yFromTop: 262)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    print("TEST: klik op rij → editor open: \(store.editingInvoice != nil) (\(store.editingInvoice?.number ?? "-"))")
                    store.editingInvoice = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        // Factuurnummer (opent PDF)
                        click(window, x: 268, yFromTop: 262)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            print("TEST: klaar")
                            exit(0)
                        }
                    }
                }
            }
            }
            }
            }
        }
    }

    /// Test van importeren: PDF uitlezen, originele PDF in het archief, meetellen in cijfers en betalingen.
    @MainActor static func selfTestImport() {
        setvbuf(stdout, nil, _IONBF, 0)
        var failures = 0
        func check(_ ok: Bool, _ what: String) { print((ok ? "OK   " : "FOUT ") + what); if !ok { failures += 1 } }

        // Tekst zoals in een zelfgemaakte (Word-)factuur
        let word = ImportedPDFInfo.parse("""
        Factuur
        Factuurnr.: 2025-017
        Datum: 3 maart 2025
        Uiterste betaaldatum: 02-04-2025
        Subtotaal € 1.100,00
        Reiskosten € 134,40
        Totaal te betalen: € 1.234,40
        """)
        check(word.number == "2025-017", "nummer uit tekst: \(word.number ?? "-")")
        check(word.date?.short == "03-03-2025", "datum uit tekst: \(word.date?.short ?? "-")")
        check(word.dueDate?.short == "02-04-2025", "vervaldatum uit tekst: \(word.dueDate?.short ?? "-")")
        check(word.total == Decimal(string: "1234.40"), "totaal uit tekst: \(word.total?.euro ?? "-")")

        let store = Store(loadAsync: false)
        store.data = sampleData()
        store.saveNow()
        let client = store.activeClients[0]

        // Een 'buitenstaande' PDF maken: een factuur met een eigen nummer, buiten de store om
        var foreign = store.makeInvoice(for: client)
        foreign.number = "2024-042"
        foreign.date = Fmt.short.date(from: "15-11-2024")!
        foreign.dueDate = foreign.date.adding(days: 14)
        foreign.lines = (0..<3).map { d in
            var l = WorkLine(); l.date = foreign.date.adding(days: -d - 3); l.hours = 9; l.hourlyRate = 95; l.commuteKm = 40; return l
        }
        let src = FileManager.default.temporaryDirectory.appendingPathComponent("medikas-import-test.pdf")
        let srcData = InvoicePDF.data(for: foreign, store: store)!
        try! srcData.write(to: src)

        let info = ImportedPDFInfo.read(src)
        check(info.number == "2024-042", "nummer uit PDF: \(info.number ?? "-")")
        check(info.date == foreign.date, "datum uit PDF: \(info.date?.short ?? "-")")
        check(info.total == foreign.total, "totaal uit PDF: \(info.total?.euro ?? "-") (verwacht \(foreign.total.euro))")

        let numberBefore = store.nextInvoiceNumber(for: Date())
        var imp = store.makeImportedInvoice(for: client, pdf: src)
        check(imp.isImported && imp.isSent && imp.number == "2024-042", "import-concept: verstuurd, nummer ingevuld")
        imp.lines = foreign.lines.map { var l = $0; l.id = UUID(); return l }
        store.save(imp)
        let saved = store.invoice(imp.id)!
        let archived = store.archivedURL(saved)
        check(archived != nil && (try? Data(contentsOf: archived!)) == srcData, "originele PDF ongewijzigd in archief: \(saved.archivedFile ?? "-")")
        check(store.importSources[imp.id] == nil, "gekozen PDF opgeruimd na bewaren")
        check(InvoicePDF.data(for: saved, store: store) == srcData, "Open/Bewaar/Mail gebruiken de originele PDF")
        check(saved.status() == .overdue, "status: \(saved.status().rawValue)")
        check(store.nextInvoiceNumber(for: Date()) == numberBefore, "nummering dit jaar loopt gewoon door: \(numberBefore)")
        check(store.nextInvoiceNumber(for: foreign.date) == "2024-043", "nummering in 2024 gaat verder na import: \(store.nextInvoiceNumber(for: foreign.date))")

        // Telt mee in statistieken
        let row = Analytics.periods(store.sentInvoices, grouping: .jaar, basis: .factuurdatum, year: 2024).first { $0.key.year == 2024 }
        check(row?.invoiced == foreign.total, "statistiek 2024 gefactureerd: \(row?.invoiced.euro ?? "-")")
        check(row?.hours == 27, "statistiek 2024 uren: \(row?.hours.fmt() ?? "-")")

        // Betaling registreren → betaald, en ontvangst telt mee
        store.markPaid(saved, on: Fmt.short.date(from: "10-12-2024")!)
        let paid = store.invoice(imp.id)!
        check(paid.status() == .paid, "na betaling: \(paid.status().rawValue)")
        check((try? Data(contentsOf: store.archivedURL(paid)!)) == srcData, "PDF ongewijzigd na betaling")
        let row2 = Analytics.periods(store.sentInvoices, grouping: .jaar, basis: .factuurdatum, year: 2024).first { $0.key.year == 2024 }
        check(row2?.received == foreign.total, "ontvangen 2024: \(row2?.received.euro ?? "-")")

        // Registratie corrigeren (nummer) → PDF verhuist mee, geen 'aangepast na verzending'
        var fix = paid; fix.number = "2024-042b"
        store.save(fix)
        let moved = store.invoice(imp.id)!
        check(moved.archivedFile?.contains("2024-042b") == true && store.archivedURL(moved) != nil, "PDF verplaatst: \(moved.archivedFile ?? "-")")
        check(moved.editedAfterSending.isEmpty, "geen 'aangepast na verzending' bij import")

        // 'Ontbrekende archiveren' overschrijft de originele PDF niet
        store.archiveMissing()
        check((try? Data(contentsOf: store.archivedURL(moved)!)) == srcData, "archiveMissing laat origineel staan")

        // Archief per maand → PDF verhuist mee
        store.setArchiveByMonth(true)
        let monthly = store.invoice(imp.id)!
        check(monthly.archivedFile?.contains("/11 november/") == true && store.archivedURL(monthly) != nil, "per maand: \(monthly.archivedFile ?? "-")")

        // Corrigeren met creditfactuur werkt ook voor een geïmporteerde factuur
        let repl = store.correct(monthly, reissue: true)
        let credit = store.invoice(store.invoice(imp.id)!.creditedByID)
        check(credit != nil && !credit!.isImported && repl?.isImported == false, "creditfactuur + nieuwe factuur zijn gewone MediKas-facturen")

        print(failures == 0 ? "ALLES OK" : "\(failures) FOUT(EN)")
        exit(failures == 0 ? 0 : 1)
    }

    /// Test van corrigeren: creditfactuur + nieuwe factuur, koppelingen, statussen, cijfers, verwijderen, versies.
    @MainActor static func selfTestEmail() {
        var failures = 0
        func check(_ ok: Bool, _ what: String) { print((ok ? "OK   " : "FOUT ") + what); if !ok { failures += 1 } }
        var s = BusinessSettings()
        s.ownerName = "A. Arts"; s.tradeName = "Waarneming Arts"; s.practiceName = "Arts BV"
        var inv = Invoice()
        inv.number = "2026-007"; inv.billTo.contactPerson = "dr. Jansen"
        var line = WorkLine(); line.date = DateField.parse("3-3-2026")!; line.hours = 8; line.hourlyRate = 100
        inv.lines = [line]; inv.dueDate = DateField.parse("2-4-2026")!

        // Standaardtekst = de oude, vaste tekst
        let t = EmailText.compose(.invoice, invoice: inv, settings: s)
        check(t.subject == "Factuur 2026-007 – Waarneming Arts", "onderwerp factuur: \(t.subject)")
        let expected = """
        Beste dr. Jansen,

        Hierbij stuur ik de factuur 2026-007 voor de waarneming (\(inv.periodText)). Het totaalbedrag is \(inv.total.euro), te voldoen vóór \(inv.dueDate.long).

        Met vriendelijke groet,

        A. Arts
        Waarneming Arts
        """
        check(t.body == expected, "tekst factuur gelijk aan de oude tekst")

        // Lege periode en handelsnaam: geen "()" en geen lege regel aan het eind
        var bare = inv; bare.lines = []; bare.billTo.contactPerson = ""
        var s2 = s; s2.tradeName = ""
        let b = EmailText.compose(.invoice, invoice: bare, settings: s2).body
        check(b.hasPrefix("Beste collega's,") && b.contains("voor de waarneming. Het") && b.hasSuffix("A. Arts"), "lege velden netjes weg")

        var credit = Invoice(); credit.number = "2026-008"; credit.kind = .credit; credit.relatedNumber = "2026-007"
        let c = EmailText.compose(.credit, invoice: credit, settings: s)
        check(c.subject == "Creditfactuur 2026-008 – Waarneming Arts" && c.body.contains("waarmee factuur 2026-007 volledig"), "creditfactuur")

        var fixed = inv; fixed.number = "2026-009"
        let k = EmailText.compose(.correction, invoice: fixed, original: inv, credit: credit, settings: s)
        check(k.body.contains("Factuur 2026-007 bevatte een fout. Daarom stuur ik creditfactuur 2026-008") && k.body.contains("gecorrigeerde factuur 2026-009"), "correctie")

        // Eigen tekst
        s.emails[.invoice] = EmailTemplate(subject: "Nota {FACTUUR} van {PRAKTIJK}", body: "Hoi {CONTACTPERSOON}, {BEDRAG} graag.")
        let own = EmailText.compose(.invoice, invoice: inv, settings: s)
        check(own.subject == "Nota 2026-007 van Naamloze praktijk" && own.body == "Hoi dr. Jansen, \(inv.total.euro) graag.", "eigen tekst: \(own.body)")

        // Opslaan/laden, en oude gegevens zonder e-mailteksten krijgen de standaard
        let round = try? JSONDecoder().decode(BusinessSettings.self, from: JSONEncoder().encode(s))
        check(round?.emails == s.emails, "eigen teksten blijven bewaard")
        let old = try? JSONDecoder().decode(BusinessSettings.self, from: Data(#"{"ownerName":"X"}"#.utf8))
        check(old?.emails == EmailTemplates(), "oud databestand krijgt standaardteksten")

        print(failures == 0 ? "Alles OK" : "\(failures) fout(en)")
        exit(failures == 0 ? 0 : 1)
    }

    @MainActor static func selfTestCorrection(pdfDir: String) {
        setvbuf(stdout, nil, _IONBF, 0)
        let store = Store(loadAsync: false)
        store.data = sampleData()
        store.saveNow()
        store.archiveMissing()
        guard let original = store.data.invoices.first(where: { $0.status() == .open }) else { print("geen open factuur"); exit(1) }
        let year = original.date.year
        let before = Analytics.periods(store.sentInvoices, grouping: .jaar, basis: .factuurdatum, year: nil)
            .first { $0.key.year == year }?.invoiced ?? 0

        guard let replacement = store.correct(original, reissue: true) else { print("correct mislukt"); exit(1) }
        let o = store.invoice(original.id)!
        let credit = store.invoice(o.creditedByID)!
        print("origineel \(o.number): status=\(o.status().rawValue) openstaand=\(o.outstanding.euro)")
        print("credit \(credit.number): kind=\(credit.kind.rawValue) totaal=\(credit.total.euro) (verwacht -\(original.total.euro)) crediteert=\(store.invoice(credit.creditsInvoiceID)?.number ?? "-")")
        print("nieuw \(replacement.number): vervangt=\(store.invoice(replacement.replacesInvoiceID)?.number ?? "-") totaal=\(replacement.total.euro)")
        print("koppeling origineel: \(store.linkSummary(o) ?? "-")")

        // Versturen → cijfers: origineel + credit vallen weg, nieuw telt
        store.markSent(credit.id); store.markSent(replacement.id)
        let after = Analytics.periods(store.sentInvoices, grouping: .jaar, basis: .factuurdatum, year: nil)
        let total = after.sum(\.invoiced)
        let beforeAll = before
        print("omzet jaar \(year) vóór: \(beforeAll.euro); na (alle jaren, credit+nieuw in \(Date().year)): totaal \(total.euro)")
        print("credit status na versturen: \(store.invoice(credit.id)!.status().rawValue), PDF: \(store.archivedURL(store.invoice(credit.id)!)?.lastPathComponent ?? "-")")

        // PDF's om te bekijken
        if let d = InvoicePDF.data(for: store.invoice(credit.id)!, store: store) { try? d.write(to: URL(fileURLWithPath: pdfDir + "/credit.pdf")) }
        if let d = InvoicePDF.data(for: store.invoice(replacement.id)!, store: store) { try? d.write(to: URL(fileURLWithPath: pdfDir + "/vervangend.pdf")) }

        // Toch bewerken van een verstuurde factuur → eerdere versie bewaard
        var edited = store.invoice(replacement.id)!
        edited.lines[0].hours += 1
        store.save(edited)
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: store.archiveFolder.appendingPathComponent("Eerdere versies").path)) ?? []
        print("eerdere versies: \(versions.count), aangepast na verzending: \(store.invoice(replacement.id)!.editedAfterSending.count)x")
        // Alleen een betaling → geen nieuwe versie
        store.addPayment(Payment(amount: 10), to: replacement.id)
        var withPayment = store.invoice(replacement.id)!; withPayment.memo = "test"
        store.save(withPayment)
        let versions2 = (try? FileManager.default.contentsOfDirectory(atPath: store.archiveFolder.appendingPathComponent("Eerdere versies").path)) ?? []
        print("na betaling+opmerking nog steeds \(versions2.count) versie(s)")

        // Creditfactuur verwijderen → koppeling weg
        store.delete(store.invoice(credit.id)!)
        print("na verwijderen credit: origineel gecrediteerd=\(store.invoice(original.id)!.isCredited) status=\(store.invoice(original.id)!.status().rawValue)")
        exit(0)
    }

    /// Toetsenbordtest in de factuur-editor: ⌘D, focus op de nieuwe regel, Tab en Return.
    @MainActor static func selfTestKeyboard() {
        setvbuf(stdout, nil, _IONBF, 0)
        func key(_ chars: String, code: UInt16, flags: NSEvent.ModifierFlags = []) {
            guard let w = NSApp.keyWindow else { print("TEST: geen actief venster"); return }
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: w.windowNumber, context: nil, characters: chars,
                                            charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) {
                    if type == .keyDown, flags.contains(.command) { _ = NSApp.mainMenu?.performKeyEquivalent(with: e); if !(w.performKeyEquivalent(with: e)) { w.sendEvent(e) } }
                    else { w.sendEvent(e) }
                }
            }
        }
        func focusDescription() -> String {
            guard let r = NSApp.keyWindow?.firstResponder else { return "geen" }
            if let tv = r as? NSTextView, tv.isFieldEditor { return "tekstveld" }
            return String(describing: type(of: r))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard let store = Store.current else { exit(1) }
            store.startNewInvoice(for: store.activeClients.first)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                let editorLines = { (store.editingInvoice != nil) }
                print("TEST: editor open: \(editorLines()), venster: \(NSApp.keyWindow?.title ?? "-")")
                // ⌘D = werkdag toevoegen
                key("d", code: 2, flags: .command)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    print("TEST: na ⌘D focus in: \(focusDescription())")
                    // Tab naar tarief, woon-werk, visites; dan Return
                    key("\t", code: 48); key("\t", code: 48); key("\t", code: 48)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        key("\r", code: 36)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                            print("TEST: na Tab×3 + Return focus in: \(focusDescription())")
                            if let w = NSApp.keyWindow, let view = w.contentView,
                               let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds),
                               let dir = ProcessInfo.processInfo.environment["MEDIKAS_TEST_SHOT"] {
                                view.cacheDisplay(in: view.bounds, to: rep)
                                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/toetsenbord.png"))
                            }
                            print("TEST: klaar")
                            exit(0)
                        }
                    }
                }
            }
        }
    }

    /// Test van de factuurfilters.
    @MainActor static func selfTestFilters() {
        let data = sampleData()
        let inv = data.invoices
        func count(_ f: InvoiceFilter) -> Int { inv.filter(f.matches).count }
        let y = Date().year
        var f = InvoiceFilter(year: nil)
        print("alle: \(count(f)) (totaal \(inv.count))")
        f.year = y; print("jaar \(y): \(count(f)) (verwacht \(inv.filter { $0.date.year == y }.count))")
        f.month = 3; print("maart \(y): \(count(f)) (verwacht \(inv.filter { $0.date.year == y && $0.date.month == 3 }.count))")
        f.month = nil; f.clientID = data.clients[0].id
        print("jaar + opdrachtgever: \(count(f)) (verwacht \(inv.filter { $0.date.year == y && $0.clientID == data.clients[0].id }.count))")
        f = InvoiceFilter(year: y, month: 1)
        f.from = nlCalendar.date(from: DateComponents(year: y, month: 4, day: 1)); f.to = nlCalendar.date(from: DateComponents(year: y, month: 6, day: 30))
        print("bereik K2 (gaat vóór maand jan): \(count(f)) (verwacht \(inv.filter { $0.date >= f.from! && $0.date <= f.to! }.count))")
        f = InvoiceFilter(year: nil, status: .betaald)
        print("status betaald: \(count(f)) (verwacht \(inv.filter { $0.status() == .paid }.count))")
        f = InvoiceFilter(year: nil, search: inv[2].number)
        print("zoeken op \(inv[2].number): \(count(f)) (verwacht 1)")
        print("periodText: '\(InvoiceFilter(year: y, month: 3).periodText)', '\(InvoiceFilter(year: nil).periodText)'")
        exit(0)
    }

    /// Test: archief per maand indelen en terug, PDF's verplaatsen.
    @MainActor static func selfTestArchiveMonth() {
        let store = Store(loadAsync: false)
        store.data = sampleData(); store.saveNow(); store.archiveMissing()
        func listing() -> [String] {
            (FileManager.default.enumerator(atPath: store.archiveFolder.path)?.allObjects as? [String] ?? []).filter { $0.hasSuffix(".pdf") }.sorted()
        }
        store.setArchiveByMonth(true)
        let monthly = listing()
        print("per maand: \(monthly.count) PDF's, bv. \(monthly.first ?? "-")")
        print("alle links kloppen: \(store.data.invoices.filter(\.isSent).allSatisfy { store.archivedURL($0) != nil })")
        var inv = store.data.invoices.first { $0.isSent }!; inv.lines[0].hours += 1; store.save(inv)
        print("na wijziging nog in maandmap: \(store.invoice(inv.id)!.archivedFile ?? "-")")
        store.setArchiveByMonth(false)
        let yearly = listing()
        print("terug per jaar: \(yearly.count) PDF's, bv. \(yearly.first ?? "-"), lege maandmappen over: \((FileManager.default.enumerator(atPath: store.archiveFolder.path)?.allObjects as? [String] ?? []).filter { $0.contains(" ") && !$0.hasSuffix(".pdf") }.count)")
        exit(0)
    }
}
