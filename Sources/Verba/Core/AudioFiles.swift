import AVFoundation

enum AudioFiles {
    /// Chunked reader for 16 kHz mono files (what Verba writes).
    static func reader(_ url: URL) throws -> () throws -> [Float]? {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard format.sampleRate == 16_000, format.channelCount == 1 else {
            throw TranscriberError(errorDescription: "Expected 16 kHz mono audio")
        }
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000 * 10)!
        return {
            guard file.framePosition < file.length else { return nil }
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let data = buffer.floatChannelData?[0] else { return nil }
            return Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)))
        }
    }

    static func duration(_ url: URL) -> Double? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    /// Re-encodes to AAC (about 15 MB per hour) and removes the PCM original.
    static func compress(_ source: URL) throws -> URL {
        let target = source.deletingPathExtension().appendingPathExtension("m4a")
        do {
            let next = try reader(source)
            let out = try AVAudioFile(forWriting: target, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32_000,
            ], commonFormat: .pcmFormatFloat32, interleaved: false)
            while let chunk = try next() {
                let buffer = AVAudioPCMBuffer(pcmFormat: out.processingFormat,
                                              frameCapacity: AVAudioFrameCount(chunk.count))!
                buffer.frameLength = buffer.frameCapacity
                chunk.withUnsafeBufferPointer {
                    buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count)
                }
                try out.write(from: buffer)
            }
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
        // `out` is closed by now, so the m4a is complete.
        try FileManager.default.removeItem(at: source)
        return target
    }
}
