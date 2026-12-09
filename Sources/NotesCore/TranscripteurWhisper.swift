import AVFoundation
import Foundation

public enum ErreurTranscription: Error, LocalizedError, Equatable {
    case moteurIntrouvable(String)
    case modeleIntrouvable(String)
    case echec(String)
    case aucuneParole

    public var errorDescription: String? {
        switch self {
        case let .moteurIntrouvable(c): "Moteur de transcription introuvable (\(c))."
        case let .modeleIntrouvable(c): "Modèle de transcription introuvable (\(c))."
        case let .echec(m): "Transcription impossible : \(m)"
        case .aucuneParole: "Aucune parole détectée dans l'enregistrement."
        }
    }
}

/// Convertit n'importe quel audio lisible (CAF, M4A, MP3, WAV) en WAV 16 kHz mono 16 bits, le format de whisper.cpp.
public enum ConvertisseurWAV {
    public static func convertir(_ source: URL, vers sortie: URL) throws -> TimeInterval {
        let entree = try AVAudioFile(forReading: source)
        let format = entree.processingFormat
        let r = try Reechantillonneur(source: format)
        let reglages: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: EcrivainCAF.frequence,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        try? FileManager.default.removeItem(at: sortie)
        let destination = try AVAudioFile(forWriting: sortie, settings: reglages, commonFormat: .pcmFormatInt16, interleaved: true)
        let cible = destination.processingFormat
        guard let lecture = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32768) else {
            throw ErreurTranscription.echec("tampon audio impossible")
        }
        var total = 0
        func ecrire(_ e: [Int16]) throws {
            guard !e.isEmpty, let b = AVAudioPCMBuffer(pcmFormat: cible, frameCapacity: AVAudioFrameCount(e.count)) else { return }
            b.frameLength = AVAudioFrameCount(e.count)
            e.withUnsafeBufferPointer { p in b.int16ChannelData![0].update(from: p.baseAddress!, count: e.count) }
            try destination.write(from: b)
            total += e.count
        }
        while entree.framePosition < entree.length {
            try entree.read(into: lecture)
            if lecture.frameLength == 0 { break }
            try ecrire(r.convertir(lecture))
        }
        try ecrire(r.vider())
        return Double(total) / Double(EcrivainCAF.frequence)
    }
}

/// whisper.cpp (`whisper-cli` de Homebrew), modèle large-v3-turbo q5_0, beam 5, détection de voix (VAD)
/// pour ne pas inventer de mots sur les silences. Processus séparé : la mémoire est rendue à la fin.
public struct TranscripteurWhisper: Transcripteur {
    public let nom = "whisper.cpp large-v3-turbo"
    public var executable: URL
    public var modele: URL
    public var modeleVAD: URL?
    public var langue = "fr"
    public var fils = 4

    public init(executable: URL, modele: URL, modeleVAD: URL?) {
        self.executable = executable
        self.modele = modele
        self.modeleVAD = modeleVAD
    }

    public static func trouverExecutable() -> URL? {
        ["/opt/homebrew/bin/whisper-cli", "/usr/local/bin/whisper-cli"].map { URL(fileURLWithPath: $0) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    public func arguments(wav: URL, sortie: URL) -> [String] {
        var a = ["-m", modele.path, "-l", langue, "-t", String(fils), "-f", wav.path, "-oj", "-of", sortie.path, "-np"]
        if let v = modeleVAD { a += ["--vad", "-vm", v.path] }
        return a
    }

    public func transcrire(_ audio: URL) async throws -> [Segment] {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { throw ErreurTranscription.moteurIntrouvable(executable.path) }
        guard FileManager.default.fileExists(atPath: modele.path) else { throw ErreurTranscription.modeleIntrouvable(modele.path) }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("notes-reunion-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let wav = temp.appendingPathComponent("audio.wav")
        let duree = try ConvertisseurWAV.convertir(audio, vers: wav)
        guard duree > 0.5 else { return [] }
        let base = temp.appendingPathComponent("sortie")
        // Mesuré : ×5 plus vite que le temps réel sur M1 ; large marge pour un Mac occupé.
        let delai = max(600, duree * 1.5)
        let r = try await ProcessusExterne.lancer(executable, arguments: arguments(wav: wav, sortie: base), delai: delai)
        if r.delaiDepasse { throw ErreurTranscription.echec("délai de \(Int(delai / 60)) min dépassé") }
        guard r.code == 0, let d = try? Data(contentsOf: base.appendingPathExtension("json")) else {
            throw ErreurTranscription.echec("whisper-cli a échoué (code \(r.code)) : \(String(r.texteErreur.suffix(300)))")
        }
        return try SortieWhisper.lire(d)
    }
}
