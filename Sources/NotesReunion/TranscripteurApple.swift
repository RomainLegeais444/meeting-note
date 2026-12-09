import AVFoundation
import Foundation
import NotesCore
import Speech

/// Moteur de secours : reconnaissance vocale d'Apple sur le Mac (×59 plus rapide, mais chiffres et échéances moins sûrs).
struct TranscripteurApple: Transcripteur {
    let nom = "Apple SpeechTranscriber"

    func transcrire(_ audio: URL) async throws -> [Segment] {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "fr_FR")) else {
            throw ErreurTranscription.moteurIntrouvable("français non pris en charge par SpeechTranscriber")
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        if let req = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await req.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let fichier = try AVAudioFile(forReading: audio)
        async let resultats: [Segment] = transcriber.results.reduce(into: [Segment]()) { acc, r in
            let t = String(r.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return }
            acc.append(Segment(debut: r.range.start.seconds, fin: r.range.end.seconds, texte: t))
        }
        if let dernier = try await analyzer.analyzeSequence(from: fichier) {
            try await analyzer.finalizeAndFinish(through: dernier)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return try await resultats
    }
}
