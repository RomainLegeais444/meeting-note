import Foundation

/// Journal lisible : ~/Library/Application Support/NotesReunion/journal.log
func journal(_ message: String) {
    let ligne = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
    let dossier = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NotesReunion")
    try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
    let url = dossier.appendingPathComponent("journal.log")
    if let h = try? FileHandle(forWritingTo: url) {
        _ = try? h.seekToEnd()
        h.write(Data(ligne.utf8))
        try? h.close()
    } else {
        try? Data(ligne.utf8).write(to: url)
    }
}
