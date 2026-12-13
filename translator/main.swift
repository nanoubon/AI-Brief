import Foundation
import Translation

// Sidecar: stdin {"target":"th","texts":["..."]} -> stdout one JSON line
// {"texts":[...]} or {"error":"...","needsDownload":true|false}. Same-length output; a failed text stays as the original.
struct Input: Decodable { let target: String; let texts: [String] }

func emit(_ obj: [String: Any]) -> Never {
    let data = try! JSONSerialization.data(withJSONObject: obj)
    FileHandle.standardOutput.write(data + Data("\n".utf8))
    exit(0)
}

guard #available(macOS 26.0, *) else { emit(["error": "Translation needs macOS 26 or newer", "needsDownload": false]) }
guard let input = try? JSONDecoder().decode(Input.self, from: FileHandle.standardInput.readDataToEndOfFile()) else {
    emit(["error": "Bad input", "needsDownload": false])
}

let source = Locale.Language(identifier: "en")
let target = Locale.Language(identifier: input.target)
switch await LanguageAvailability().status(from: source, to: target) {
case .installed: break
case .supported: emit(["error": "Download the language pack in System Settings > General > Language & Region > Translation Languages", "needsDownload": true])
default: emit(["error": "Language not supported", "needsDownload": false])
}

let session = TranslationSession(installedSource: source, target: target)
var out: [String] = []
for text in input.texts {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { out.append(text); continue }
    let t = try? await session.translate(trimmed).targetText.trimmingCharacters(in: .whitespacesAndNewlines)
    out.append(t.flatMap { $0.isEmpty ? nil : $0 } ?? text)
}
emit(["texts": out])
