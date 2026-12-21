import AppKit

/// Texts of the saved games menu.
struct SaveTexts {
    let title, save, last, load, delete, none, automatic, saved, loaded, wait, bad, ask, yes, no: String
    static let all: [String: SaveTexts] = [
        "en": SaveTexts(title: "Saved Games", save: "Save Game", last: "Continue Last", load: "Load Game", delete: "Delete Game", none: "No saved games", automatic: "automatic", saved: "Game saved", loaded: "Game loaded",
                        wait: "It will be saved when this scene ends", bad: "This saved game cannot be opened", ask: "Move the game saved on %@ to the Trash?", yes: "Move to Trash", no: "Cancel"),
        "es": SaveTexts(title: "Partida", save: "Guardar partida", last: "Continuar la última", load: "Cargar partida", delete: "Borrar partida", none: "No hay partidas guardadas", automatic: "automática", saved: "Partida guardada", loaded: "Partida cargada",
                        wait: "Se guardará cuando acabe esta escena", bad: "Esta partida no se puede abrir", ask: "¿Tirar a la papelera la partida del %@?", yes: "Tirar", no: "Cancelar"),
        "fr": SaveTexts(title: "Parties", save: "Enregistrer la partie", last: "Reprendre la dernière", load: "Charger une partie", delete: "Supprimer une partie", none: "Aucune partie enregistrée", automatic: "automatique", saved: "Partie enregistrée", loaded: "Partie chargée",
                        wait: "La partie sera enregistrée à la fin de la scène", bad: "Impossible d’ouvrir cette partie", ask: "Placer la partie du %@ dans la corbeille ?", yes: "Placer dans la corbeille", no: "Annuler"),
        "de": SaveTexts(title: "Spielstände", save: "Spiel sichern", last: "Letztes fortsetzen", load: "Spiel laden", delete: "Spielstand löschen", none: "Keine Spielstände", automatic: "automatisch", saved: "Spiel gesichert", loaded: "Spiel geladen",
                        wait: "Wird gesichert, sobald die Szene endet", bad: "Dieser Spielstand kann nicht geöffnet werden", ask: "Spielstand vom %@ in den Papierkorb legen?", yes: "In den Papierkorb", no: "Abbrechen"),
        "it": SaveTexts(title: "Partite", save: "Salva partita", last: "Continua l’ultima", load: "Carica partita", delete: "Elimina partita", none: "Nessuna partita salvata", automatic: "automatica", saved: "Partita salvata", loaded: "Partita caricata",
                        wait: "Verrà salvata alla fine della scena", bad: "Impossibile aprire questa partita", ask: "Spostare nel Cestino la partita del %@?", yes: "Sposta nel Cestino", no: "Annulla"),
        "pt": SaveTexts(title: "Jogos guardados", save: "Guardar jogo", last: "Continuar o último", load: "Carregar jogo", delete: "Apagar jogo", none: "Não há jogos guardados", automatic: "automático", saved: "Jogo guardado", loaded: "Jogo carregado",
                        wait: "Será guardado quando a cena terminar", bad: "Não é possível abrir este jogo", ask: "Mover para o Lixo o jogo de %@?", yes: "Mover para o Lixo", no: "Cancelar"),
        "ca": SaveTexts(title: "Partida", save: "Desa la partida", last: "Continua l’última", load: "Carrega una partida", delete: "Esborra una partida", none: "No hi ha partides desades", automatic: "automàtica", saved: "Partida desada", loaded: "Partida carregada",
                        wait: "Es desarà quan acabi aquesta escena", bad: "Aquesta partida no es pot obrir", ask: "Voleu llençar a la paperera la partida del %@?", yes: "Llença", no: "Cancel·la"),
    ]
}

/// Menu with saved games. It lives in the Mac's menu bar, so it never covers the game.
final class SaveMenu: NSObject, NSMenuDelegate, NSMenuItemValidation {
    private struct File: Codable { var version = 1, date: Date, picture: Data?, state: Data }
    private let t: SaveTexts, locale: Locale
    private let loadMenu = NSMenu(), deleteMenu = NSMenu()
    weak var window: NSWindow?
    /// Where the saved games of the current game are; nil when nothing is open.
    var folder: URL? { didSet { if folder != oldValue { begin() } } }
    /// Asks the game for its state. The answer can arrive later and on any thread.
    var capture: ((@escaping (Data?) -> Void) -> Void)?
    var restore: ((Data, @escaping (Bool) -> Void) -> Void)?
    var picture: (() -> CGImage?)?
    private var since = Date(), auto: URL?, busy = false, title = ""

    init(language: String) { t = SaveTexts.all[language] ?? SaveTexts.all["en"]!; locale = Locale(identifier: language); super.init()
        loadMenu.delegate = self; deleteMenu.delegate = self
        Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in self?.autosave(nil) }
    }
    func add(to bar: NSMenu) {
        let m = NSMenu(title: t.title), i = NSMenuItem(); i.submenu = m; bar.addItem(i)
        m.addItem(withTitle: t.save, action: #selector(save), keyEquivalent: "s").target = self
        m.addItem(withTitle: t.last, action: #selector(loadLast), keyEquivalent: "l").target = self
        m.addItem(.separator())
        m.addItem(withTitle: t.load, action: nil, keyEquivalent: "").submenu = loadMenu
        m.addItem(withTitle: t.delete, action: nil, keyEquivalent: "").submenu = deleteMenu
    }
    func validateMenuItem(_ i: NSMenuItem) -> Bool { i.action == #selector(loadLast) ? !files().isEmpty : i.action == #selector(save) ? folder != nil : true }

    private func begin() { since = Date(); auto = nil; busy = false }
    private func date(_ u: URL) -> Date { ((try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate) ?? .distantPast }
    private func isAuto(_ u: URL) -> Bool { u.lastPathComponent.hasPrefix("auto ") }
    private func files() -> [URL] {
        guard let folder else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []).filter { $0.pathExtension == "save" }.sorted { date($0) > date($1) }
    }
    private func stamp() -> String { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"; return f.string(from: Date()) }
    private func label(_ u: URL) -> String { let f = DateFormatter(); f.locale = locale; f.setLocalizedDateFormatFromTemplate("dMMMMjjmm"); return f.string(from: date(u)) }

    private func write(_ u: URL, _ done: ((Bool) -> Void)?) {
        guard !busy, let capture else { done?(false); return }
        busy = true
        capture { [weak self] d in
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                guard let d else { done?(false); return }
                var small: Data?
                if let i = self.picture?() {
                    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 160, pixelsHigh: 120, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
                    NSGraphicsContext.current?.cgContext.draw(i, in: CGRect(x: 0, y: 0, width: 160, height: 120)); NSGraphicsContext.restoreGraphicsState()
                    small = r.representation(using: .png, properties: [:])
                }
                let e = PropertyListEncoder(); e.outputFormat = .binary
                try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                done?((try? e.encode(File(date: Date(), picture: small, state: d)).write(to: u, options: .atomic)) != nil)
            }
        }
    }
    private func read(_ u: URL) -> File? { (try? Data(contentsOf: u)).flatMap { try? PropertyListDecoder().decode(File.self, from: $0) } }

    @objc private func save() {
        guard let folder else { return }
        var answered = false
        write(folder.appendingPathComponent(stamp() + ".save")) { [weak self] ok in answered = true; if let self { ok ? self.note(self.t.saved) : NSSound.beep() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in if let self, !answered { self.note(self.t.wait) } }
    }
    @objc private func loadLast() { if let u = files().first { open(u) } }
    @objc private func loadOne(_ i: NSMenuItem) { if let u = i.representedObject as? URL { open(u) } }
    private func open(_ u: URL) {
        guard let f = read(u), let restore else { failed(); return }
        restore(f.state) { ok in DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if ok { self.since = .distantPast; self.note(self.t.loaded) } else { self.failed() }
        } }
    }
    private func failed() { let a = NSAlert(); a.messageText = t.bad; a.runModal() }
    @objc private func deleteOne(_ i: NSMenuItem) {
        guard let u = i.representedObject as? URL else { return }
        let a = NSAlert(); a.messageText = t.ask.replacingOccurrences(of: "%@", with: label(u)); a.addButton(withTitle: t.yes); a.addButton(withTitle: t.no)
        if a.runModal() == .alertFirstButtonReturn { try? FileManager.default.trashItem(at: u, resultingItemURL: nil) }
    }
    /// The answer appears for a moment in the title of the window.
    private func note(_ s: String) {
        guard let w = window else { return }
        if title.isEmpty || !w.title.hasPrefix(title) { title = w.title }
        let t = title; w.title = t + " — " + s
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak w] in if w?.title == t + " — " + s { w?.title = t } }
    }

    /// One automatic copy per session, refreshed every two minutes and on quitting. The last three sessions are kept.
    func autosave(_ done: (() -> Void)?) {
        guard let folder, -since.timeIntervalSinceNow > 60 else { done?(); return }
        if auto == nil {
            files().filter(isAuto).dropFirst(2).forEach { try? FileManager.default.removeItem(at: $0) }
            auto = folder.appendingPathComponent("auto \(stamp()).save")
        }
        write(auto!) { _ in done?() }
    }
    /// Use from applicationShouldTerminate: waits a moment for the last automatic copy.
    func quitting() -> NSApplication.TerminateReply {
        var replied = false
        let go = { if !replied { replied = true; NSApp.reply(toApplicationShouldTerminate: true) } }
        DispatchQueue.main.async { self.autosave(go) }
        let late = Timer(timeInterval: 1.5, repeats: false) { _ in go() }
        RunLoop.main.add(late, forMode: .common)
        return .terminateLater
    }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        for u in files() {
            let i = m.addItem(withTitle: label(u) + (isAuto(u) ? "  (\(t.automatic))" : ""), action: m === deleteMenu ? #selector(deleteOne(_:)) : #selector(loadOne(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = u
            if let p = read(u)?.picture, let g = NSImage(data: p) { g.size = NSSize(width: 80, height: 60); i.image = g }
        }
        if m.items.isEmpty { m.addItem(withTitle: t.none, action: nil, keyEquivalent: "") }
    }
}
