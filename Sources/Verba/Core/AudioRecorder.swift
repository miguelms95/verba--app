import AVFoundation

/// Captures the default microphone as 16 kHz mono. Short dictations stay in memory;
/// once `persist(to:)` is called the audio goes to disk instead.
final class AudioRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "verba.recorder", qos: .userInteractive)
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var observer: NSObjectProtocol?
    private var samples: [Float] = []
    private var file: AVAudioFile?
    private var frames = 0
    private var currentLevel: Float = 0

    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000,
                                      channels: 1, interleaved: false)!

    var level: Float { lock.withLock { currentLevel } }
    /// Every captured chunk, on the audio thread. Set before `start`.
    var onSamples: (([Float]) -> Void)?

    func start(onError: @escaping (Error) -> Void) {
        lock.withLock {
            samples = []
            file = nil
            frames = 0
            currentLevel = 0
        }
        queue.async {
            do { try self.startEngine() } catch { onError(error) }
        }
    }

    /// Moves what was captured so far into `url` and keeps appending there. PCM survives a crash.
    func persist(to url: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        ]
        let newFile = try AVAudioFile(forWriting: url, settings: settings,
                                      commonFormat: .pcmFormatFloat32, interleaved: false)
        try lock.withLock {
            if !samples.isEmpty { try newFile.write(from: Self.buffer(samples)) }
            samples = []
            file = newFile
        }
    }

    /// Returns the in-memory audio (empty if persisted) and the duration in seconds.
    @discardableResult
    func stop() -> (samples: [Float], duration: Double) {
        queue.sync { stopEngine() }
        return lock.withLock {
            defer { samples = []; file = nil }
            return (samples, Double(frames) / 16_000)
        }
    }

    private func startEngine() throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0,
              let converter = AVAudioConverter(from: inputFormat, to: Self.format) else {
            throw TranscriberError(errorDescription: tr("No microphone available"))
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            self?.append(buffer, converter: converter)
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
        // Plugging in AirPods etc. stops the engine: restart on the new device.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            self?.queue.async {
                guard let self, self.engine === engine else { return }
                self.stopEngine()
                try? self.startEngine()
            }
        }
    }

    private func stopEngine() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func append(_ buffer: AVAudioPCMBuffer, converter: AVAudioConverter) {
        let ratio = Self.format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: capacity) else { return }
        var consumed = false
        converter.convert(to: out, error: nil) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        let count = Int(out.frameLength)
        guard count > 0, let data = out.floatChannelData?[0] else { return }
        let chunk = UnsafeBufferPointer(start: data, count: count)
        onSamples?(Array(chunk))
        let rms = (chunk.reduce(0) { $0 + $1 * $1 } / Float(count)).squareRoot()
        lock.withLock {
            frames += count
            currentLevel = min(1, rms * 8)
            if let file {
                try? file.write(from: out)
            } else {
                samples.append(contentsOf: chunk)
            }
        }
    }

    private static func buffer(_ samples: [Float]) -> AVAudioPCMBuffer {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer {
            buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count)
        }
        return buffer
    }
}
