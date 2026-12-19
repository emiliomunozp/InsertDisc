import Foundation

/// Un juego en marcha en su propio hilo. La usan las apps de macOS y de Windows.
public final class Sesion {
    public let juego: Juego, j: Reproductor
    private let fin = DispatchSemaphore(value: 0)
    private var empezada = false

    public init(_ juego: Juego, audio: SalidaAudio) {
        self.juego = juego
        j = Reproductor(juego: juego, reloj: RelojReal()); j.audio = audio
    }
    /// `alTerminar` recibe true si el juego se cerró solo, y false si lo detuvo la app.
    public func empezar(_ alTerminar: @escaping (Bool) -> Void) {
        empezada = true
        let t = Thread { [self] in
            if j.arrancar() { j.correr() }
            let solo = !detenida
            fin.signal()
            alTerminar(solo)
        }
        t.name = "motor"; t.stackSize = 8 << 20; t.qualityOfService = .userInteractive; t.start()
    }
    private let candado = NSLock()
    private var _detenida = false
    private var detenida: Bool { candado.lock(); defer { candado.unlock() }; return _detenida }
    public func detener() {
        guard empezada else { return }
        candado.lock(); _detenida = true; candado.unlock()
        j.detener(); _ = fin.wait(timeout: .now() + 2)
        for c in 1...8 { j.audio?.parar(c) }
    }
}

/// Textos de la interfaz, en español o en inglés según el sistema.
public let enEspanol = Locale.preferredLanguages.first?.hasPrefix("es") ?? false
public func L(_ en: String, _ es: String) -> String { enEspanol ? es : en }

public func explicar(_ e: Error) -> String {
    switch e as? Juego.Fallo {
    case .noEsDirector?: return L("This file is not a Macromedia Director game.", "Este archivo no es un juego de Macromedia Director.")
    case .version(let v)?: return L("This game was made with Director \(Juego.version(v)). For now only Director 5 games can be opened.", "Este juego se hizo con Director \(Juego.version(v)). De momento solo se abren los de Director 5.")
    case .carpetaSinJuego?: return L("There is no supported game in this folder. Choose the game's .EXE file.", "En esta carpeta no hay ningún juego compatible. Elige el archivo .EXE del juego.")
    default: return L("The file cannot be read.", "No se puede leer el archivo.")
    }
}
public let ayudaGeneral = L("""
    Open the game's original .EXE file, from its folder or its CD. You can also drag it onto this window.

    If the game has no .EXE, open its first .DIR or .DXR movie.

    Only games made with Macromedia Director 5 can be opened, and some may not work properly yet.
    """, """
    Abre el archivo .EXE original del juego, desde su carpeta o su CD. También puedes arrastrarlo a esta ventana.

    Si el juego no tiene .EXE, abre su primera película .DIR o .DXR.

    Solo se abren juegos hechos con Macromedia Director 5, y puede que algunos todavía no funcionen bien.
    """)
