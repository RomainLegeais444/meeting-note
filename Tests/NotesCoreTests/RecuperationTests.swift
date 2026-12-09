import AVFoundation
import Foundation
import Testing
@testable import NotesCore

@Suite struct RecuperationTests {
    func dossierTemp() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("nr-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func sinus(secondes: Double, frequence: Double = 440, amplitude: Double = 0.5) -> [Int16] {
        let n = Int(secondes * Double(EcrivainCAF.frequence))
        return (0..<n).map { i in Int16(amplitude * 32767 * sin(2 * .pi * frequence * Double(i) / Double(EcrivainCAF.frequence))) }
    }

    @Test func fichierFermeEstLisible() throws {
        let url = try dossierTemp().appendingPathComponent("a.caf")
        let e = try EcrivainCAF(url: url)
        e.ajouter(sinus(secondes: 2))
        try e.fermer()
        let f = try AVAudioFile(forReading: url)
        #expect(f.fileFormat.sampleRate == 16000)
        #expect(f.fileFormat.channelCount == 1)
        #expect(f.length == 32000)
        #expect(e.echantillonsEcrits == 32000)
    }

    // Review Focus 1 : ce qui est sur le disque au moment d'un plantage reste lisible.
    // On copie le fichier en cours d'écriture (jamais fermé) : c'est exactement ce que verrait l'appli au relancement.
    @Test func cafTronqueEstLisible() throws {
        let dossier = try dossierTemp()
        let url = dossier.appendingPathComponent("en-cours.caf")
        let e = try EcrivainCAF(url: url)
        e.ajouter(sinus(secondes: 3))
        try e.synchroniser()
        let copie = dossier.appendingPathComponent("apres-plantage.caf")
        try FileManager.default.copyItem(at: url, to: copie)
        #expect(abs(try EcrivainCAF.duree(copie) - 3) < 0.01)
        let f = try AVAudioFile(forReading: copie)
        #expect(f.length == 48000)
    }

    @Test func remplirDeSilenceAligneLesPistes() throws {
        let url = try dossierTemp().appendingPathComponent("b.caf")
        let e = try EcrivainCAF(url: url)
        e.ajouter(sinus(secondes: 1))
        e.completerJusqua(echantillons: 20000)
        #expect(e.echantillonsEcrits == 20000)
        e.completerJusqua(echantillons: 100) // jamais de recul
        #expect(e.echantillonsEcrits == 20000)
        try e.fermer()
        #expect(try AVAudioFile(forReading: url).length == 20000)
    }

    @Test func reechantillonne48kStereoEn16kMono() throws {
        let source = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 2, interleaved: false)!
        let r = try Reechantillonneur(source: source)
        let buf = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: 48000)!
        buf.frameLength = 48000
        for c in 0..<2 { for i in 0..<48000 { buf.floatChannelData![c][i] = Float(0.5 * sin(2 * .pi * 440 * Double(i) / 48000)) } }
        var total = r.convertir(buf)
        total += r.vider()
        #expect(abs(total.count - 16000) < 400)
        let crete = total.map { abs(Int($0)) }.max() ?? 0
        #expect(crete > 12000 && crete < 20000) // ~0,5 × 32767, mono = moyenne des deux canaux identiques
    }

    @Test func mixageProduitUnM4aDeLaBonneDuree() async throws {
        let dossier = try dossierTemp()
        let micro = dossier.appendingPathComponent("micro.caf"), sys = dossier.appendingPathComponent("systeme.caf")
        let a = try EcrivainCAF(url: micro); a.ajouter(sinus(secondes: 2, frequence: 300)); try a.fermer()
        let b = try EcrivainCAF(url: sys); b.ajouter(sinus(secondes: 1.5, frequence: 500)); try b.fermer()
        let sortie = dossier.appendingPathComponent("audio.m4a")
        try await Mixeur.mixer(pistes: [micro, sys], vers: sortie)
        let f = try AVAudioFile(forReading: sortie)
        let duree = Double(f.length) / f.fileFormat.sampleRate
        #expect(abs(duree - 2) < 0.1)
    }

    @Test func mixageAvecUneSeulePiste() async throws {
        let dossier = try dossierTemp()
        let micro = dossier.appendingPathComponent("micro.caf")
        let a = try EcrivainCAF(url: micro); a.ajouter(sinus(secondes: 1)); try a.fermer()
        let sortie = dossier.appendingPathComponent("audio.m4a")
        try await Mixeur.mixer(pistes: [micro, dossier.appendingPathComponent("absent.caf")], vers: sortie)
        #expect(FileManager.default.fileExists(atPath: sortie.path))
    }
}
