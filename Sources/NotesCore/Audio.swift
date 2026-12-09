import AVFoundation
import Foundation

/// Convertit n'importe quel flux PCM (micro 48 kHz, son de l'ordinateur 48 kHz stéréo…)
/// en échantillons 16 bits, 16 kHz, mono, au fil de l'eau.
public final class Reechantillonneur: @unchecked Sendable {
    public let source: AVAudioFormat
    private let cible = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(EcrivainCAF.frequence), channels: 1, interleaved: true)!
    private let convertisseur: AVAudioConverter

    public init(source: AVAudioFormat) throws {
        guard let c = AVAudioConverter(from: source, to: cible) else {
            throw NSError(domain: "NotesReunion", code: 1, userInfo: [NSLocalizedDescriptionKey: "Format audio non convertible : \(source)"])
        }
        c.downmix = true
        self.source = source
        convertisseur = c
    }

    public func convertir(_ buffer: AVAudioPCMBuffer) -> [Int16] {
        var fourni = false
        return executer { statut in
            if fourni { statut.pointee = .noDataNow; return nil }
            fourni = true
            statut.pointee = .haveData
            return buffer
        }
    }

    /// Rend les derniers échantillons retenus par le filtre de conversion.
    public func vider() -> [Int16] {
        let r = executer { statut in statut.pointee = .endOfStream; return nil }
        convertisseur.reset()
        return r
    }

    private func executer(_ entree: @escaping (UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer?) -> [Int16] {
        var resultat: [Int16] = []
        while true {
            guard let sortie = AVAudioPCMBuffer(pcmFormat: cible, frameCapacity: 4096) else { break }
            var erreur: NSError?
            let st = convertisseur.convert(to: sortie, error: &erreur) { _, statut in entree(statut) }
            if sortie.frameLength > 0, let p = sortie.int16ChannelData?[0] {
                resultat.append(contentsOf: UnsafeBufferPointer(start: p, count: Int(sortie.frameLength)))
            }
            if st != .haveData || sortie.frameLength < sortie.frameCapacity { break }
        }
        return resultat
    }
}

/// Mélange les pistes d'une note (micro, son de l'ordinateur) en un seul `audio.m4a` (AAC 16 kHz mono).
public enum Mixeur {
    public static func mixer(pistes: [URL], vers sortie: URL) async throws {
        let fichiers = try pistes.filter { FileManager.default.fileExists(atPath: $0.path) }.map { try AVAudioFile(forReading: $0) }
        guard !fichiers.isEmpty else {
            throw NSError(domain: "NotesReunion", code: 2, userInfo: [NSLocalizedDescriptionKey: "Aucune piste audio à mélanger."])
        }
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(EcrivainCAF.frequence), channels: 1)!
        try? FileManager.default.removeItem(at: sortie)
        let reglages: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: EcrivainCAF.frequence,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 32000,
        ]
        let destination = try AVAudioFile(forWriting: sortie, settings: reglages, commonFormat: .pcmFormatFloat32, interleaved: false)
        let bloc: AVAudioFrameCount = 16000
        let total = fichiers.map(\.length).max() ?? 0
        var position: AVAudioFramePosition = 0
        let lecture = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: bloc)!
        while position < total {
            let n = AVAudioFrameCount(min(Int64(bloc), total - position))
            let mix = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n)!
            mix.frameLength = n
            let m = mix.floatChannelData![0]
            for i in 0..<Int(n) { m[i] = 0 }
            for f in fichiers where f.framePosition < f.length {
                lecture.frameLength = 0
                try f.read(into: lecture, frameCount: min(n, AVAudioFrameCount(f.length - f.framePosition)))
                let l = lecture.floatChannelData![0]
                for i in 0..<Int(lecture.frameLength) { m[i] += l[i] }
            }
            for i in 0..<Int(n) { m[i] = max(-1, min(1, m[i])) }
            try destination.write(from: mix)
            position += AVAudioFramePosition(n)
        }
    }
}
