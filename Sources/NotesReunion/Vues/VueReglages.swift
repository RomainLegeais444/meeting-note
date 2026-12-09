import AppKit
import NotesCore
import SwiftUI

struct VueReglages: View {
    @EnvironmentObject private var reglages: Reglages

    var body: some View {
        Form {
            Section("Raccourcis clavier") {
                LabeledContent("Démarrer ou terminer") { ChampRaccourci(raccourci: $reglages.raccourciEnregistrement) }
                LabeledContent("Pause ou reprise") { ChampRaccourci(raccourci: $reglages.raccourciPause) }
                Button("Revenir à ⌥⌘R et ⌥⌘P") {
                    reglages.raccourciEnregistrement = .enregistrementParDefaut
                    reglages.raccourciPause = .pauseParDefaut
                    ControleurEnregistrement.shared.installerRaccourcis()
                }
            }
            Section("Enregistrement") {
                Toggle("Capter aussi le son de l'ordinateur (visio, appel)", isOn: $reglages.sonOrdinateur)
                Toggle("Rappel au démarrage : « Préviens que tu enregistres »", isOn: $reglages.rappel)
                Toggle("Proposer d'enregistrer quand un appel démarre", isOn: $reglages.detectionAppel)
            }
            Section("Démarrage et notes") {
                Toggle("Ouvrir Lib Meeting Notes à l'ouverture de session", isOn: $reglages.ouvertureSession)
                Button("Modifier la consigne de synthèse…") {
                    NSWorkspace.shared.open(ServiceTraitement.dossierAppli.appendingPathComponent("modele-synthese.md"))
                }
                if let a = Importeur.dossierATraiter {
                    Button("Ouvrir le dossier iCloud « À traiter »") { NSWorkspace.shared.open(a) }
                }
            }
            Section("Dépannage") {
                Button("Ouvrir le journal") {
                    let url = DossierNote.racineParDefaut.deletingLastPathComponent().appendingPathComponent("journal.log")
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 600)
        .padding(.vertical, 8)
    }
}

/// Bouton qui écoute la prochaine combinaison de touches. Échap annule.
struct ChampRaccourci: View {
    @Binding var raccourci: Raccourci
    @State private var ecoute = false
    @State private var moniteur: Any?

    var body: some View {
        Button(ecoute ? "Tape la combinaison…" : raccourci.description) {
            ecoute ? finir() : commencer()
        }
        .frame(minWidth: 140)
    }

    private func commencer() {
        ecoute = true
        ControleurEnregistrement.shared.suspendreRaccourcis()
        moniteur = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { finir(); return nil } // Échap
            let r = Raccourci(codeTouche: UInt32(e.keyCode), modificateurs: Self.carbon(e.modifierFlags))
            if r.estValide {
                raccourci = r
                finir()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func finir() {
        if let m = moniteur { NSEvent.removeMonitor(m) }
        moniteur = nil
        ecoute = false
        ControleurEnregistrement.shared.installerRaccourcis()
    }

    static func carbon(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.command) { m |= Raccourci.commande }
        if f.contains(.option) { m |= Raccourci.option }
        if f.contains(.control) { m |= Raccourci.controle }
        if f.contains(.shift) { m |= Raccourci.majuscule }
        return m
    }
}
