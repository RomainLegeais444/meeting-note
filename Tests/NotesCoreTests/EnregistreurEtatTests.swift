import Foundation
import Testing
@testable import NotesCore

@Suite struct EnregistreurEtatTests {
    @Test func demarrerPuisTerminer() {
        var m = MachineEnregistreur()
        #expect(m.etat == .repos)
        #expect(m.basculerEnregistrement() == [.demarrer])
        #expect(m.etat == .enregistrement)
        #expect(m.basculerEnregistrement() == [.terminer])
        #expect(m.etat == .finalisation)
        m.finalisationTerminee()
        #expect(m.etat == .repos)
    }

    @Test func pauseEtReprise() {
        var m = MachineEnregistreur()
        _ = m.basculerEnregistrement()
        #expect(m.basculerPause() == [.suspendre])
        #expect(m.etat == .pause)
        #expect(m.basculerPause() == [.reprendre])
        #expect(m.etat == .enregistrement)
    }

    @Test func terminerDepuisLaPause() {
        var m = MachineEnregistreur()
        _ = m.basculerEnregistrement()
        _ = m.basculerPause()
        #expect(m.basculerEnregistrement() == [.terminer])
        #expect(m.etat == .finalisation)
    }

    @Test func pauseAuReposNeFaitRien() {
        var m = MachineEnregistreur()
        #expect(m.basculerPause() == [])
        #expect(m.etat == .repos)
    }

    // Review Focus 4 : appuis répétés pendant une transition.
    @Test func appuisRepetes() {
        var m = MachineEnregistreur()
        _ = m.basculerEnregistrement()
        _ = m.basculerEnregistrement()
        #expect(m.basculerEnregistrement() == [])
        #expect(m.basculerEnregistrement() == [])
        #expect(m.basculerPause() == [])
        #expect(m.etat == .finalisation)
    }

    @Test func repartApresUneErreur() {
        var m = MachineEnregistreur()
        _ = m.basculerEnregistrement()
        m.echec("micro indisponible")
        #expect(m.etat == .erreur("micro indisponible"))
        #expect(m.basculerEnregistrement() == [.demarrer])
    }

    @Test func dureeSansLesPauses() {
        var c = Chrono()
        let t0 = Date(timeIntervalSince1970: 1000)
        c.demarrer(t0)
        c.suspendre(t0.addingTimeInterval(10))
        #expect(c.duree(t0.addingTimeInterval(60)) == 10)
        c.reprendre(t0.addingTimeInterval(60))
        #expect(c.duree(t0.addingTimeInterval(65)) == 15)
    }
}
