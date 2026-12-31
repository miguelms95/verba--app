import AVFoundation

enum AudioFiles {
    /// Chunked reader for 16 kHz mono files (what Verba writes).
    static func reader(_ url: URL) throws -> () throws -> [Float]? {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard format.sampleRate == 16_000, format.channelCount == 1 else {
            throw TranscriberError(errorDescription: tr("Expected 16 kHz mono audio"))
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

    /// Converts any audio or video file macOS can read into the 16 kHz mono CAF Verba works with.
    static func convert(_ source: URL, to target: URL) async throws {
        let asset = AVURLAsset(url: source)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard !tracks.isEmpty else {
            throw TranscriberError(errorDescription: tr("No audio in %@", source.lastPathComponent))
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        reader.add(output)
        guard reader.startReading() else {
            throw reader.error ?? TranscriberError(errorDescription: tr("Could not read the audio"))
        }
        do {
            let file = try AVAudioFile(forWriting: target, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            ], commonFormat: .pcmFormatFloat32, interleaved: false)
            while let sample = output.copyNextSampleBuffer() {
                let count = CMSampleBufferGetNumSamples(sample)
                guard count > 0, let block = CMSampleBufferGetDataBuffer(sample),
                      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                    frameCapacity: AVAudioFrameCount(count)) else { continue }
                buffer.frameLength = buffer.frameCapacity
                let status = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * 4,
                                                        destination: buffer.floatChannelData![0])
                guard status == noErr else { throw TranscriberError(errorDescription: tr("Could not read the audio")) }
                try file.write(from: buffer)
            }
            if reader.status == .failed { throw reader.error! }
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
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
