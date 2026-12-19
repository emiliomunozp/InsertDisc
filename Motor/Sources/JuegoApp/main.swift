import AppKit
import DirectorCore

/// Descripción del juego (Resources/juego.json).
struct Ficha: Decodable { var titulo: String, inicio: String, ayuda: String }

/// Carpeta con los datos: la incluida en la app, la recordada o la que elija el usuario.
func buscarDatos(_ ficha: Ficha) -> URL? {
    func vale(_ u: URL) -> Bool {
        guard let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil) else { return false }
        for (n, caso) in e.enumerated() {
            if n > 20_000 { return false }   // carpeta demasiado grande: no es la del juego
            if let f = caso as? URL, f.lastPathComponent.uppercased() == ficha.inicio.uppercased() { return true }
        }
        return false
    }
    let incluida = Bundle.main.resourceURL!.appendingPathComponent("Datos")
    if vale(incluida) { return incluida }
    let clave = "carpeta"
    if let r = UserDefaults.standard.string(forKey: clave), vale(URL(fileURLWithPath: r)) { return URL(fileURLWithPath: r) }
    NSApp.activate(ignoringOtherApps: true)
    var aviso = "Esta app no incluye el juego. Elige la carpeta o el CD con tu copia original de «\(ficha.titulo)»."
    while true {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.message = aviso; p.prompt = "Elegir"
        guard p.runModal() == .OK, let u = p.url else { return nil }
        if vale(u) { UserDefaults.standard.set(u.path, forKey: clave); return u }
        aviso = "Ahí no está \(ficha.inicio). Elige la carpeta o el CD que lo contiene."
    }
}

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
    let j: Reproductor
    private let lienzo = CALayer()
    var cursor = NSCursor.arrow { didSet { window?.invalidateCursorRects(for: self) } }
    private let ancho = 640.0, alto = 480.0

    init(_ j: Reproductor) {
        self.j = j
        super.init(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        wantsLayer = true
        layer!.backgroundColor = .black
        lienzo.magnificationFilter = .nearest; lienzo.minificationFilter = .linear
        lienzo.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer!.addSublayer(lienzo)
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
    func mostrar(_ i: CGImage) { lienzo.contents = i }
    override func resetCursorRects() { addCursorRect(bounds, cursor: cursor) }

    private func punto(_ e: NSEvent) -> (Int, Int) {
        let p = convert(e.locationInWindow, from: nil), z = zona
        return (max(0, min(639, Int((p.x - z.minX) * ancho / max(z.width, 1)))), max(0, min(479, Int((p.y - z.minY) * alto / max(z.height, 1)))))
    }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }
    private func mods(_ e: NSEvent) { j.modificadores(mayus: e.modifierFlags.contains(.shift), opcion: e.modifierFlags.contains(.option)) }
    override func mouseMoved(with e: NSEvent) { let p = punto(e); j.mover(p.0, p.1) }
    override func mouseDragged(with e: NSEvent) { mouseMoved(with: e) }
    override func mouseDown(with e: NSEvent) { mods(e); let p = punto(e); j.enviar(.baja(p.0, p.1)) }
    override func mouseUp(with e: NSEvent) { mods(e); let p = punto(e); j.enviar(.sube(p.0, p.1)) }
    override func flagsChanged(with e: NSEvent) { mods(e) }
    override func keyDown(with e: NSEvent) { mods(e); if let c = e.characters, !c.isEmpty { j.enviar(.tecla(c)) } }
}

final class Delegado: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let ficha: Ficha, audio = Audio()
    private var j: Reproductor!
    var ventana: NSWindow!, pantalla: Pantalla!
    private let oculto = NSCursor(image: NSImage(size: NSSize(width: 16, height: 16)), hotSpot: .zero)
    private let candado = NSLock()
    private var ultima: ([UInt8], Int, Int)?
    private var pendiente = false
    private let fin = DispatchSemaphore(value: 0)

    init(ficha: Ficha) { self.ficha = ficha }
    func applicationDidFinishLaunching(_ n: Notification) {
        guard let datos = buscarDatos(ficha) else { NSApp.terminate(nil); return }
        j = Reproductor(carpeta: datos, reloj: RelojReal())
        pantalla = Pantalla(j)
        let disp = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        let e = max(1, min(2, min((disp.width - 40) / 640, (disp.height - 60) / 480)))
        ventana = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640 * e, height: 480 * e), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        ventana.title = ficha.titulo; ventana.contentAspectRatio = NSSize(width: 4, height: 3); ventana.contentMinSize = NSSize(width: 480, height: 360)
        ventana.collectionBehavior = .fullScreenPrimary; ventana.backgroundColor = .black
        ventana.contentView = pantalla; ventana.delegate = self; ventana.isReleasedWhenClosed = false
        ventana.center(); ventana.makeKeyAndOrderFront(nil); ventana.makeFirstResponder(pantalla)
        NSApp.activate(ignoringOtherApps: true)

        j.audio = audio
        j.alPresentar = { [self] p, w, h in
            candado.lock(); ultima = (p, w, h); let ya = pendiente; pendiente = true; candado.unlock()
            if !ya { DispatchQueue.main.async { self.refrescar() } }
        }
        j.alCursor = { [self] c in DispatchQueue.main.async { self.pantalla.cursor = c == .oculto ? self.oculto : .arrow } }
        j.alPitar = { DispatchQueue.main.async { NSSound.beep() } }
        j.alImprimir = { [self] p, w, h in if let i = imagen(p, w, h) { DispatchQueue.main.async { self.imprimir(i, w, h) } } }
        j.alAvisar = { NSLog("%@", $0) }
        let t = Thread { [self] in
            if j.cargar(ficha.inicio) { j.correr() }
            fin.signal()
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        t.name = "motor"; t.stackSize = 8 << 20; t.qualityOfService = .userInteractive; t.start()
    }
    private func refrescar() {
        candado.lock(); let u = ultima; pendiente = false; candado.unlock()
        if let (p, w, h) = u, let i = imagen(p, w, h) { pantalla.mostrar(i) }
    }
    private func imprimir(_ i: CGImage, _ w: Int, _ h: Int) {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.orientation = .landscape; info.horizontalPagination = .fit; info.verticalPagination = .fit
        let v = NSImageView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        v.image = NSImage(cgImage: i, size: NSSize(width: w, height: h))
        NSPrintOperation(view: v, printInfo: info).runModal(for: ventana, delegate: nil, didRun: nil, contextInfo: nil)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { guard let j else { return }; j.detener(); _ = fin.wait(timeout: .now() + 1) }

    @objc func ayuda(_ s: Any?) {
        let a = NSAlert(); a.messageText = ficha.titulo; a.informativeText = ficha.ayuda; if let ventana { a.beginSheetModal(for: ventana) }
    }
    @objc func silenciar(_ s: NSMenuItem) { audio.silencio.toggle(); s.state = audio.silencio ? .on : .off }
}

func construirMenu(_ t: String, _ d: Delegado) -> NSMenu {
    let barra = NSMenu()
    func menu(_ n: String, _ f: (NSMenu) -> Void) { let i = NSMenuItem(), m = NSMenu(title: n); f(m); i.submenu = m; barra.addItem(i) }
    menu(t) { m in
        m.addItem(withTitle: "Acerca de \(t)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        m.addItem(.separator())
        m.addItem(withTitle: "Ocultar \(t)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        m.addItem(withTitle: "Salir de \(t)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
    menu("Juego") { m in m.addItem(withTitle: "Silenciar", action: #selector(Delegado.silenciar(_:)), keyEquivalent: "m").target = d }
    menu("Visualización") { m in
        let i = m.addItem(withTitle: "Pantalla completa", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        i.keyEquivalentModifierMask = [.command, .control]
    }
    menu("Ayuda") { m in m.addItem(withTitle: "Cómo se juega", action: #selector(Delegado.ayuda(_:)), keyEquivalent: "?").target = d }
    return barra
}

let rec = Bundle.main.resourceURL!
guard let d = try? Data(contentsOf: rec.appendingPathComponent("juego.json")), let ficha = try? JSONDecoder().decode(Ficha.self, from: d) else {
    FileHandle.standardError.write("No encuentro juego.json: ejecuta la app empaquetada.\n".data(using: .utf8)!); exit(1)
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegado = Delegado(ficha: ficha)
app.mainMenu = construirMenu(ficha.titulo, delegado)
app.delegate = delegado
app.run()
