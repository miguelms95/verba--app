import Foundation

// `Verba --transcribe file [es|en|auto]` prints a transcript of a 16 kHz mono file, without the UI.
let arguments = CommandLine.arguments
if arguments.count >= 3, arguments[1] == "--transcribe" {
    Task {
        do {
            let language = arguments.count > 3 ? LanguageChoice(rawValue: arguments[3]) ?? .auto : .auto
            let next = try AudioFiles.reader(URL(fileURLWithPath: arguments[2]))
            let started = Date()
            let result = try await Transcriber().transcribe(
                language: language,
                vocabulary: ProcessInfo.processInfo.environment["VERBA_VOCABULARY"] ?? "", next: next)
            print("[\(result.language), \(String(format: "%.2f", Date().timeIntervalSince(started))) s incl. model load]")
            print(result.text)
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    dispatchMain()
} else if arguments.count >= 3, arguments[1] == "--live" {
    // `Verba --live file [es|en|auto]` replays a file through the live preview.
    let transcriber = Transcriber()
    let live = LiveTranscriber(transcriber: transcriber)
    Task {
        _ = try await transcriber.transcribe(samples: [], language: .es)  // loads the models
        let language = arguments.count > 3 ? LanguageChoice(rawValue: arguments[3]) ?? .auto : .auto
        let next = try AudioFiles.reader(URL(fileURLWithPath: arguments[2]))
        var last = ""
        live.start(language: language, vocabulary: "") { last = $0; print("…", $0.suffix(90)) }
        while let chunk = try next() {
            for start in stride(from: 0, to: chunk.count, by: 1600) {
                live.feed(Array(chunk[start..<min(start + 1600, chunk.count)]))
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        try await Task.sleep(for: .seconds(1))
        print("LAST:", last)
        exit(0)
    }
    dispatchMain()
} else if arguments.count >= 4, arguments[1] == "--record-call-audio", #available(macOS 14.2, *) {
    // `open -n Verba.app --args --record-call-audio <seconds> <file.caf>` checks call capture on its own.
    let tap = SystemAudioTap()
    do {
        try tap.start(writingTo: URL(fileURLWithPath: arguments[3]))
        RunLoop.main.run(until: Date().addingTimeInterval(Double(arguments[2]) ?? 5))
        tap.stop()
        exit(0)
    } catch {
        try? error.localizedDescription.write(toFile: arguments[3] + ".error", atomically: true, encoding: .utf8)
        exit(1)
    }
} else {
    VerbaApp.main()
}
