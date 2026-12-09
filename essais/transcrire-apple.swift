// Essai : transcription française sur l'appareil avec SpeechAnalyzer (macOS 26+).
// Usage : transcrire-apple <audio> <sortie.txt>
import AVFoundation
import Foundation
import Speech

let args = CommandLine.arguments
guard args.count == 3 else {
    FileHandle.standardError.write("usage: transcrire-apple <audio> <sortie.txt>\n".data(using: .utf8)!)
    exit(2)
}
let entree = URL(fileURLWithPath: args[1])
let sortie = URL(fileURLWithPath: args[2])

func log(_ s: String) { FileHandle.standardError.write((s + "\n").data(using: .utf8)!) }

do {
    guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "fr_FR")) else {
        log("ERREUR: fr_FR non pris en charge par SpeechTranscriber")
        exit(1)
    }
    log("locale: \(locale.identifier)")
    let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])

    let installes = await SpeechTranscriber.installedLocales
    log("installé avant: \(installes.contains { $0.identifier(.bcp47) == locale.identifier(.bcp47) })")
    let t0 = Date()
    if let req = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
        log("téléchargement du modèle Apple…")
        try await req.downloadAndInstall()
        log(String(format: "modèle installé en %.1f s", Date().timeIntervalSince(t0)))
    }

    let analyzer = SpeechAnalyzer(modules: [transcriber])
    let fichier = try AVAudioFile(forReading: entree)
    let dureeAudio = Double(fichier.length) / fichier.processingFormat.sampleRate

    let debut = Date()
    async let lignes: [String] = transcriber.results.reduce(into: [String]()) { acc, r in
        let txt = String(r.text.characters).trimmingCharacters(in: .whitespaces)
        if !txt.isEmpty { acc.append(txt) }
    }
    if let dernier = try await analyzer.analyzeSequence(from: fichier) {
        try await analyzer.finalizeAndFinish(through: dernier)
    } else {
        await analyzer.cancelAndFinishNow()
    }
    let texte = try await lignes.joined(separator: "\n")
    let duree = Date().timeIntervalSince(debut)
    try texte.write(to: sortie, atomically: true, encoding: .utf8)
    log(String(format: "audio %.1f s, traitement %.1f s, facteur temps réel x%.1f", dureeAudio, duree, dureeAudio / duree))
} catch {
    log("ERREUR: \(error)")
    exit(1)
}
