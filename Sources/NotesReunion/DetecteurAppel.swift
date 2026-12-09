import Foundation
import NotesCore

/// Surveille chaque seconde les processus qui ouvrent le micro ; propose d'enregistrer quand un appel démarre,
/// et termine l'enregistrement quand l'appel qu'on enregistrait est fini depuis 10 s
/// (un micro coupé un instant, en sourdine ou au changement d'AirPods, ne termine rien).
@MainActor
final class DetecteurAppel {
    static let shared = DetecteurAppel()
    static let delaiDeGrace: TimeInterval = 10
    private let regle = RegleAppel()
    private var minuterie: Timer?
    private(set) var appelActuel: AppelDetecte?
    private var derniereVue = Date.distantPast
    private var inconnusJournalises = Set<String>()
    private let idNotification = "appel-detecte"
    private let file = DispatchQueue(label: "studio.liberum.notesreunion.detecteur", qos: .utility)

    func demarrer() {
        guard minuterie == nil else { return }
        minuterie = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [file] _ in
            file.async {
                let liste = ListeProcessusAudio.lire() // appels Core Audio hors du fil principal
                Task { @MainActor in DetecteurAppel.shared.verifier(liste) }
            }
        }
    }

    private func verifier(_ processus: [ProcessusAudio]) {
        let appel = regle.appelEnCours(processus)
        journaliserInconnus(processus)
        let controleur = ControleurEnregistrement.shared
        if let a = appel {
            derniereVue = Date()
            guard appelActuel == nil else { return }
            appelActuel = a
            journal("appel détecté : \(a.libelle) (pid \(a.pid))")
            guard Reglages.shared.detectionAppel, controleur.etat == .repos || controleur.estEnErreur else { return }
            Notifications.shared.envoyer(titre: "\(a.libelle) : appel en cours", texte: "Enregistrer cet appel ?", categorie: Notifications.categorieAppel, identifiant: idNotification, info: ["appli": a.libelle])
        } else if let a = appelActuel, Date().timeIntervalSince(derniereVue) >= Self.delaiDeGrace {
            appelActuel = nil
            journal("appel terminé : \(a.libelle)")
            Notifications.shared.retirer(identifiant: idNotification)
            controleur.appelTermine()
        }
    }

    /// Note une fois chaque processus inconnu qui ouvre le micro : sert à compléter la liste des applis d'appel.
    private func journaliserInconnus(_ processus: [ProcessusAudio]) {
        for p in processus where p.micro && p.pid != ProcessInfo.processInfo.processIdentifier {
            let cle = p.identifiant.isEmpty ? p.nom : p.identifiant
            if inconnusJournalises.insert(cle).inserted {
                journal("micro ouvert par : \(cle) (pid \(p.pid))")
            }
        }
    }
}
