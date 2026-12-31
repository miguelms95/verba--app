import AVFoundation
import CoreAudio

/// Records what the Mac is playing (the other people in a call) to a 16 kHz mono file.
/// macOS asks for "System Audio Recording" the first time; without it the file is silent.
@available(macOS 14.2, *)
final class SystemAudioTap: @unchecked Sendable {
    private let queue = DispatchQueue(label: "verba.systemaudio", qos: .userInitiated)
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private var file: AVAudioFile?
    private var written: AVAudioFramePosition = 0
    private var started = Date()

    func start(writingTo url: URL) throws {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .unmuted
        do {
            try check(AudioHardwareCreateProcessTap(description, &tap))

            var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            var asbd = AudioStreamBasicDescription()
            var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            try check(AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &asbd))
            guard let inputFormat = AVAudioFormat(streamDescription: &asbd),
                  let converter = AVAudioConverter(from: inputFormat, to: AudioRecorder.format) else {
                throw TranscriberError(errorDescription: tr("Unsupported call audio format"))
            }

            // A private device that only carries the tap, so changing headphones doesn't matter.
            let aggregate: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Verba call audio",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceTapListKey: [[
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true,
                ]],
            ]
            try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device))

            file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            ], commonFormat: .pcmFormatFloat32, interleaved: false)
            written = 0
            started = Date()

            try check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { [weak self] _, input, _, _, _ in
                guard let buffer = AVAudioPCMBuffer(pcmFormat: inputFormat, bufferListNoCopy: input,
                                                    deallocator: nil) else { return }
                self?.append(buffer, converter: converter)
            })
            try check(AudioDeviceStart(device, proc))
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        if device != kAudioObjectUnknown {
            if let proc {
                AudioDeviceStop(device, proc)
                AudioDeviceDestroyIOProcID(device, proc)
            }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        proc = nil
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
        // Waits for a write in progress, then keeps the track as long as the recording.
        queue.sync {
            pad(upTo: AVAudioFramePosition(Date().timeIntervalSince(started) * 16_000))
            file = nil
        }
    }

    private func append(_ buffer: AVAudioPCMBuffer, converter: AVAudioConverter) {
        let ratio = 16_000 / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let file, let out = AVAudioPCMBuffer(pcmFormat: AudioRecorder.format, frameCapacity: capacity)
        else { return }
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
        guard out.frameLength > 0 else { return }
        // Nothing may arrive while nothing plays: fill the gap so both tracks stay in step.
        let expected = AVAudioFramePosition(Date().timeIntervalSince(started) * 16_000) - Int64(out.frameLength)
        if expected - written > 8_000 { pad(upTo: expected) }
        try? file.write(from: out)
        written += AVAudioFramePosition(out.frameLength)
    }

    private func pad(upTo frame: AVAudioFramePosition) {
        guard let file else { return }
        while written < frame {
            let count = AVAudioFrameCount(min(frame - written, 16_000))
            guard let silence = AVAudioPCMBuffer(pcmFormat: AudioRecorder.format, frameCapacity: count) else { return }
            silence.frameLength = count
            silence.floatChannelData![0].update(repeating: 0, count: Int(count))
            guard (try? file.write(from: silence)) != nil else { return }
            written += AVAudioFramePosition(count)
        }
    }

    private func check(_ status: OSStatus) throws {
        if status != noErr {
            throw TranscriberError(errorDescription: tr("Could not record call audio (%d)", status))
        }
    }
}
