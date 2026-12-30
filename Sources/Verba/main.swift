import Foundation

// `Verba --transcribe file [es|en|auto]` prints a transcript of a 16 kHz mono file, without the UI.
let arguments = CommandLine.arguments
if arguments.count >= 3, arguments[1] == "--transcribe" {
    Task {
        do {
            let language = arguments.count > 3 ? LanguageChoice(rawValue: arguments[3]) ?? .auto : .auto
            let next = try AudioFiles.reader(URL(fileURLWithPath: arguments[2]))
            let started = Date()
            let result = try await Transcriber().transcribe(language: language, next: next)
            print("[\(result.language), \(String(format: "%.2f", Date().timeIntervalSince(started))) s incl. model load]")
            print(result.text)
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    dispatchMain()
} else {
    VerbaApp.main()
}
