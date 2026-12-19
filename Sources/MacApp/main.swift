import AppKit
import DirectorCore

let paletaRGBA: [UInt32] = Paleta.mac.map { UInt32($0.0) | UInt32($0.1) << 8 | UInt32($0.2) << 16 | 0xff00_0000 }

func imagen(_ p: [UInt8], _ w: Int, _ h: Int) -> CGImage? {
    var px = [UInt32](repeating: 0, count: w * h)
    for i in 0..<min(px.count, p.count) { px[i] = paletaRGBA[Int(p[i])] }
    let d = px.withUnsafeBytes { Data($0) }
    guard let prov = CGDataProvider(data: d as CFData) else { return nil }
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
}

final class Pantalla: NSView {
    weak var j: Reproductor?
    var alSoltar: ((URL) -> Void)?
    var alPulsar: ((Int, Int, Bool) -> Void)?   // solo en la pantalla de inicio
    private let lienzo = CALayer()
    var cursor = NSCursor.arrow { didSet { window?.invalidateCursorRects(for: self) } }
    private var ancho = 640.0, alto = 480.0

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        wantsLayer = true
        layer!.backgroundColor = .black
        lienzo.magnificationFilter = .nearest; lienzo.minificationFilter = .linear
        lienzo.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer!.addSublayer(lienzo)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }

    private var zona: CGRect {
        let e = min(bounds.width / ancho, bounds.height / alto)
        return CGRect(x: ((bounds.width - ancho * e) / 2).rounded(), y: ((bounds.height - alto * e) / 2).rounded(), width: ancho * e, height: alto * e)
    }
    override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); lienzo.frame = zona; CATransaction.commit() }
    func mostrar(_ i: CGImage?) {
        lienzo.contents = i
        if let i, Double(i.width) != ancho || Double(i.height) != alto {
            ancho = Double(i.width); alto = Double(i.height); needsLayout = true
            window?.contentAspectRatio = NSSize(width: ancho, height: alto)
        }
    }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        guard let u = NSURL(from: s.draggingPasteboard) as URL? else { return false }
        DispatchQueue.main.async { self.alSoltar?(u) }
        return true
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: cursor) }

    private func punto(_ e: NSEvent) -> (Int, Int) {
        let p = convert(e.locationInWindow, from: nil), z = zona
        return (max(0, min(Int(ancho) - 1, Int((p.x - z.minX) * ancho / max(z.width, 1)))), max(0, min(Int(alto) - 1, Int((p.y - z.minY) * alto / max(z.height, 1)))))
    }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }
    private func mods(_ e: NSEvent) { j?.modificadores(mayus: e.modifierFlags.contains(.shift), opcion: e.modifierFlags.contains(.option)) }
    override func mouseMoved(with e: NSEvent) { let p = punto(e); j?.mover(p.0, p.1) }
    override func mouseDragged(with e: NSEvent) { mouseMoved(with: e) }
    override func mouseDown(with e: NSEvent) { mods(e); let p = punto(e); if let j { j.enviar(.baja(p.0, p.1)) } else { alPulsar?(p.0, p.1, true) } }
    override func mouseUp(with e: NSEvent) { mods(e); let p = punto(e); if let j { j.enviar(.sube(p.0, p.1)) } else { alPulsar?(p.0, p.1, false) } }
    override func flagsChanged(with e: NSEvent) { mods(e) }
    override func keyDown(with e: NSEvent) { mods(e); if let c = e.characters, !c.isEmpty { j?.enviar(.tecla(c)) } }
}

final class Delegado: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let audio = Audio()
    private var sesion: Sesion?, pendienteAbrir: URL?
    private var ventana: NSWindow!
    private let pantalla = Pantalla()
    private let oculto = NSCursor(image: NSImage(size: NSSize(width: 16, height: 16)), hotSpot: .zero)
    private let candado = NSLock()
    private var ultima: ([UInt8], Int, Int)?
    private var pendiente = false
    /// Copia personal: la app lleva el juego dentro, con su título y su ayuda.
    private let incluido = Bundle.main.resourceURL!.appendingPathComponent("Game")
    private let nombreApp = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "InsertDisc"
    private var llevaJuego: Bool { FileManager.default.fileExists(atPath: incluido.path) }

    func application(_ a: NSApplication, open urls: [URL]) { if ventana == nil { pendienteAbrir = urls.first } else if let u = urls.first { abrir(u) } }
    func applicationDidFinishLaunching(_ n: Notification) {
        let disp = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        let e = max(1, min(2, min((disp.width - 40) / 640, (disp.height - 60) / 480)))
        ventana = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640 * e, height: 480 * e), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        ventana.title = nombreApp; ventana.contentAspectRatio = NSSize(width: 4, height: 3); ventana.contentMinSize = NSSize(width: 480, height: 360)
        ventana.collectionBehavior = .fullScreenPrimary; ventana.backgroundColor = .black
        ventana.contentView = pantalla; ventana.delegate = self; ventana.isReleasedWhenClosed = false
        ventana.center(); ventana.makeKeyAndOrderFront(nil); ventana.makeFirstResponder(pantalla)
        pantalla.alSoltar = { [weak self] in self?.abrir($0) }
        pantalla.alPulsar = { [weak self] x, y, baja in
            let dentro = Portada.enBoton(x, y)
            self?.pantalla.mostrar(imagen(Portada.dibujar(pulsado: baja && dentro), Portada.w, Portada.h))
            if !baja && dentro { self?.elegir(nil) }
        }
        if !llevaJuego { pantalla.mostrar(imagen(Portada.dibujar(), Portada.w, Portada.h)) }
        NSApp.activate(ignoringOtherApps: true)
        if llevaJuego { abrir(incluido) } else if let u = pendienteAbrir { abrir(u) }
    }
    @objc func elegir(_ s: Any?) {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = true; p.prompt = L("Open", "Abrir")
        p.message = L("Choose the game's .EXE file, or the folder or CD that contains it.", "Elige el archivo .EXE del juego, o la carpeta o el CD que lo contiene.")
        p.beginSheetModal(for: ventana) { [self] r in if r == .OK, let u = p.url { DispatchQueue.main.async { self.abrir(u) } } }
    }
    private func abrir(_ u: URL) {
        let juego: Juego
        do { juego = try Juego(abrir: u) } catch {
            let a = NSAlert(); a.messageText = L("“\(u.lastPathComponent)” cannot be opened", "No se puede abrir «\(u.lastPathComponent)»"); a.informativeText = explicar(error)
            a.beginSheetModal(for: ventana); return
        }
        sesion?.detener()
        let s = Sesion(juego, audio: audio), j = s.j
        sesion = s; pantalla.j = j
        candado.lock(); ultima = nil; candado.unlock(); pantalla.mostrar(nil); pantalla.cursor = .arrow
        ventana.title = llevaJuego ? nombreApp : juego.titulo
        j.alPresentar = { [weak self, weak j] p, w, h in
            guard let self else { return }
            candado.lock(); ultima = (p, w, h); let ya = pendiente; pendiente = true; candado.unlock()
            if !ya { DispatchQueue.main.async { self.refrescar(j) } }
        }
        j.alCursor = { [weak self] c in DispatchQueue.main.async { guard let self else { return }; self.pantalla.cursor = c == .oculto ? self.oculto : .arrow } }
        j.alPitar = { DispatchQueue.main.async { NSSound.beep() } }
        j.alImprimir = { [weak self] p, w, h in if let i = imagen(p, w, h) { DispatchQueue.main.async { self?.imprimir(i, w, h) } } }
        j.alAvisar = { NSLog("%@", $0) }
        s.empezar { solo in if solo { DispatchQueue.main.async { NSApp.terminate(nil) } } }
    }
    private func refrescar(_ j: Reproductor?) {
        candado.lock(); let u = ultima; pendiente = false; candado.unlock()
        if j === sesion?.j, let (p, w, h) = u, let i = imagen(p, w, h) { pantalla.mostrar(i) }
    }
    private func imprimir(_ i: CGImage, _ w: Int, _ h: Int) {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.orientation = .landscape; info.horizontalPagination = .fit; info.verticalPagination = .fit
        let v = NSImageView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        v.image = NSImage(cgImage: i, size: NSSize(width: w, height: h))
        NSPrintOperation(view: v, printInfo: info).runModal(for: ventana, delegate: nil, didRun: nil, contextInfo: nil)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { sesion?.detener() }

    @objc func ayuda(_ s: Any?) {
        let a = NSAlert(); a.messageText = nombreApp
        a.informativeText = Bundle.main.object(forInfoDictionaryKey: "GameHelp") as? String ?? ayudaGeneral
        a.beginSheetModal(for: ventana)
    }
    @objc func silenciar(_ s: NSMenuItem) { audio.silencio.toggle(); s.state = audio.silencio ? .on : .off }

    func menu() -> NSMenu {
        let barra = NSMenu(), t = nombreApp
        func menu(_ n: String, _ f: (NSMenu) -> Void) { let i = NSMenuItem(), m = NSMenu(title: n); f(m); i.submenu = m; barra.addItem(i) }
        menu(t) { m in
            m.addItem(withTitle: L("About \(t)", "Acerca de \(t)"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
            m.addItem(.separator())
            m.addItem(withTitle: L("Hide \(t)", "Ocultar \(t)"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
            m.addItem(withTitle: L("Quit \(t)", "Salir de \(t)"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        }
        menu(L("Game", "Juego")) { m in
            if !llevaJuego { m.addItem(withTitle: L("Open…", "Abrir…"), action: #selector(elegir(_:)), keyEquivalent: "o").target = self }
            m.addItem(withTitle: L("Mute", "Silenciar"), action: #selector(silenciar(_:)), keyEquivalent: "m").target = self
        }
        menu(L("View", "Visualización")) { m in
            let i = m.addItem(withTitle: L("Full Screen", "Pantalla completa"), action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            i.keyEquivalentModifierMask = [.command, .control]
        }
        menu(L("Help", "Ayuda")) { m in m.addItem(withTitle: L("How it works", "Cómo se usa"), action: #selector(ayuda(_:)), keyEquivalent: "?").target = self }
        return barra
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegado = Delegado()
app.mainMenu = delegado.menu()
app.delegate = delegado
app.run()
