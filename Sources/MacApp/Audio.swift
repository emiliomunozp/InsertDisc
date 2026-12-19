import AVFoundation
import DirectorCore

/// Mezclador: un nodo por canal de Director, todo remuestreado a 44,1 kHz mono.
final class Audio: SalidaAudio {
    private let motor = AVAudioEngine()
    private let formato = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var nodos: [AVAudioPlayerNode] = []
    private let cola = DispatchQueue(label: "audio")
    private var buferes: [ObjectIdentifier: (Sonido, AVAudioPCMBuffer)] = [:]
    private var observador: NSObjectProtocol?

    init() {
        for _ in 0..<9 { let n = AVAudioPlayerNode(); motor.attach(n); motor.connect(n, to: motor.mainMixerNode, format: formato); nodos.append(n) }
        try? motor.start()
        // Al cambiar de auriculares o altavoces el motor se detiene: se vuelve a arrancar.
        observador = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: motor, queue: nil) { [weak self] _ in
            self?.cola.async { try? self?.motor.start() }
        }
    }
    var silencio = false { didSet { motor.mainMixerNode.outputVolume = silencio ? 0 : 1 } }

    private func bufer(_ s: Sonido) -> AVAudioPCMBuffer? {
        if let b = buferes[ObjectIdentifier(s)] { return b.1 }
        let n = Int(Double(s.muestras.count) * 44100 / s.hz)
        guard n > 0, let b = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        b.frameLength = AVAudioFrameCount(n)
        let o = b.floatChannelData![0], paso = s.hz / 44100
        for i in 0..<n {
            let p = Double(i) * paso, k = Int(p), f = Float(p - Double(k))
            let x = s.muestras[min(k, s.muestras.count - 1)], y = s.muestras[min(k + 1, s.muestras.count - 1)]
            o[i] = x + (y - x) * f
        }
        if buferes.count > 60 { buferes.removeAll() }
        buferes[ObjectIdentifier(s)] = (s, b)
        return b
    }
    func tocar(_ c: Int, _ s: Sonido) {
        cola.async { [self] in
            guard nodos.indices.contains(c), let b = bufer(s) else { return }
            if !motor.isRunning { try? motor.start() }
            guard motor.isRunning else { return }
            nodos[c].stop(); nodos[c].volume = 1
            nodos[c].scheduleBuffer(b, at: nil, options: s.bucle ? .loops : [])
            nodos[c].play()
        }
    }
    func parar(_ c: Int) { cola.async { [self] in if nodos.indices.contains(c) { nodos[c].stop() } } }
    func volumen(_ c: Int, _ v: Float) { cola.async { [self] in if nodos.indices.contains(c) { nodos[c].volume = v } } }
}
