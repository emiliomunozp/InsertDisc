import AVFoundation
import DirectorCore

/// Mixer: one node per Director channel, everything resampled to 44.1 kHz mono.
final class Audio: AudioOutput {
    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var nodes: [AVAudioPlayerNode] = []
    private let queue = DispatchQueue(label: "audio")
    private var buffers: [ObjectIdentifier: (Sound, AVAudioPCMBuffer)] = [:]
    private var observer: NSObjectProtocol?

    init() {
        for _ in 0..<9 { let n = AVAudioPlayerNode(); engine.attach(n); engine.connect(n, to: engine.mainMixerNode, format: format); nodes.append(n) }
        try? engine.start()
        // The engine stops when headphones or speakers change: start it again.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.queue.async { try? self?.engine.start() }
        }
    }
    var muted = false { didSet { engine.mainMixerNode.outputVolume = muted ? 0 : 1 } }

    private func buffer(_ s: Sound) -> AVAudioPCMBuffer? {
        if let b = buffers[ObjectIdentifier(s)] { return b.1 }
        let n = Int(Double(s.samples.count) * 44100 / s.hz)
        guard n > 0, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        b.frameLength = AVAudioFrameCount(n)
        let o = b.floatChannelData![0], step = s.hz / 44100
        for i in 0..<n {
            let p = Double(i) * step, k = Int(p), f = Float(p - Double(k))
            let x = s.samples[min(k, s.samples.count - 1)], y = s.samples[min(k + 1, s.samples.count - 1)]
            o[i] = x + (y - x) * f
        }
        if buffers.count > 60 { buffers.removeAll() }
        buffers[ObjectIdentifier(s)] = (s, b)
        return b
    }
    func play(_ c: Int, _ s: Sound) {
        queue.async { [self] in
            guard nodes.indices.contains(c), let b = buffer(s) else { return }
            if !engine.isRunning { try? engine.start() }
            guard engine.isRunning else { return }
            nodes[c].stop(); nodes[c].volume = 1
            nodes[c].scheduleBuffer(b, at: nil, options: s.loop ? .loops : [])
            nodes[c].play()
        }
    }
    func stop(_ c: Int) { queue.async { [self] in if nodes.indices.contains(c) { nodes[c].stop() } } }
    func volume(_ c: Int, _ v: Float) { queue.async { [self] in if nodes.indices.contains(c) { nodes[c].volume = v } } }
}
