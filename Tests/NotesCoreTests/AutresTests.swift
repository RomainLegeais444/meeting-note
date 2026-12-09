import Foundation
import Testing
@testable import NotesCore

@Suite struct RaccourciTests {
    @Test func affichageParDefaut() {
        #expect(Raccourci.enregistrementParDefaut.description == "⌥⌘R")
        #expect(Raccourci.pauseParDefaut.description == "⌥⌘P")
    }

    @Test func allerRetourJSON() throws {
        let r = Raccourci(codeTouche: 15, modificateurs: Raccourci.commande | Raccourci.option | Raccourci.majuscule)
        let d = try JSONEncoder().encode(r)
        #expect(try JSONDecoder().decode(Raccourci.self, from: d) == r)
        #expect(r.description == "⌥⇧⌘R")
    }

    @Test func sansModificateurRefuse() {
        #expect(!Raccourci(codeTouche: 15, modificateurs: 0).estValide)
        #expect(!Raccourci(codeTouche: 15, modificateurs: Raccourci.majuscule).estValide)
        #expect(Raccourci.enregistrementParDefaut.estValide)
    }
}

@Suite struct DetectionAppelTests {
    let regle = RegleAppel()

    @Test func telephoneQuiOuvreLeMicro() {
        let p = [ProcessusAudio(pid: 10, identifiant: "com.apple.mobilephone", nom: "Phone", micro: true)]
        #expect(regle.appelEnCours(p)?.libelle == "Téléphone")
    }

    @Test func serviceDAppelSansIdentifiant() {
        let p = [ProcessusAudio(pid: 11, identifiant: "", nom: "avconferenced", micro: true)]
        #expect(regle.appelEnCours(p)?.libelle == "Appel")
    }

    @Test func micDeSiriOuDictéeIgnore() {
        let p = [
            ProcessusAudio(pid: 12, identifiant: "com.apple.CoreSpeech", nom: "corespeechd", micro: true),
            ProcessusAudio(pid: 13, identifiant: "com.apple.mobilephone", nom: "Phone", micro: false),
        ]
        #expect(regle.appelEnCours(p) == nil)
    }

    // Les applis Electron ouvrent le micro depuis un processus auxiliaire (« ….helper »).
    @Test func processusAuxiliaire() {
        let p = [ProcessusAudio(pid: 15, identifiant: "com.microsoft.teams2.helper", nom: "Microsoft Teams Helper", micro: true)]
        #expect(regle.appelEnCours(p)?.libelle == "Teams")
    }

    @Test func prefixeSansPointNeCorrespondPas() {
        let p = [ProcessusAudio(pid: 16, identifiant: "us.zoom.xosfaux", nom: "x", micro: true)]
        #expect(regle.appelEnCours(p) == nil)
    }

    @Test func visioZoom() {
        let p = [ProcessusAudio(pid: 14, identifiant: "us.zoom.xos", nom: "zoom.us", micro: true)]
        #expect(regle.appelEnCours(p)?.libelle == "Zoom")
    }
}

@Suite struct DossierNoteTests {
    @Test func identifiantDate() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Paris")!
        let d = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 15, minute: 4, second: 7))!
        #expect(DossierNote.identifiant(pour: d, fuseau: cal.timeZone) == "2026-12-09_150407")
    }

    @Test func metaAllerRetour() throws {
        let racine = FileManager.default.temporaryDirectory.appendingPathComponent("nr-\(UUID().uuidString)")
        let n = try DossierNote.creer(dans: racine, debut: Date(timeIntervalSince1970: 0), source: .enregistrement)
        var m = n.meta
        m.duree = 42
        m.etat = .aTraiter
        try n.enregistrer(m)
        let relu = try DossierNote.ouvrir(n.url)
        #expect(relu.meta.duree == 42)
        #expect(relu.meta.etat == .aTraiter)
        #expect(relu.meta.source == .enregistrement)
    }
}
