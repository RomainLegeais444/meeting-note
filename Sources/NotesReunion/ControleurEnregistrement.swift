import AVFoundation
import Foundation
import NotesCore

/// Chef d'orchestre de l'enregistrement : raccourcis → machine à états → captures → fichiers.
@MainActor
final class ControleurEnregistrement: ObservableObject {
    static let shared = ControleurEnregistrement()

    @Published private(set) var etat: EtatEnregistreur = .repos
    @Published private(set) var niveau: Float = 0
    @Published private(set) var sonOrdinateurActif = false
    @Published private(set) var derniereNote: URL?
    /// Notes tapées dans le panneau, gardées sur le disque à chaque frappe.
    @Published var notes = "" { didSet { if notes != oldValue { garderNotes() } } }

    private var machine = MachineEnregistreur()
    private var chrono = Chrono()
    private var note: DossierNote?
    private var ecrivains: [EcrivainCAF] = []
    private var micro: CaptureMicro?
    private var systeme: CaptureSysteme?
    private var minuterie: Timer?
    private var demarrage: Task<Void, Never>?
    private var enregistreUnAppel = false
    private var source: SourceNote = .enregistrement
    private var appli: String?

    var estEnErreur: Bool {
        if case .erreur = etat { return true }
        return false
    }

    func duree(_ t: Date = Date()) -> TimeInterval { chrono.duree(t) }

    // MARK: commandes

    func basculerEnregistrement() { appliquer(machine.basculerEnregistrement()) }
    func basculerPause() { appliquer(machine.basculerPause()) }

    func enregistrerAppel(appli: String?) {
        guard etat == .repos || estEnErreur else { return }
        guard DetecteurAppel.shared.appelActuel != nil else {
            journal("notification d'appel périmée ignorée (l'appel est terminé)")
            return
        }
        source = .appel
        self.appli = appli
        enregistreUnAppel = true
        basculerEnregistrement()
    }

    /// L'appel qu'on enregistrait est terminé : on termine aussi l'enregistrement.
    func appelTermine() {
        guard enregistreUnAppel, etat == .enregistrement || etat == .pause else { return }
        journal("fin d'appel : enregistrement terminé automatiquement")
        basculerEnregistrement()
    }

    private func appliquer(_ commandes: [Commande]) {
        etat = machine.etat
        for c in commandes {
            switch c {
            case .demarrer: demarrage = Task { await demarrer() }
            case .suspendre: suspendre()
            case .reprendre: reprendre()
            case .terminer: Task { await terminer() }
            }
        }
    }

    // MARK: étapes

    private func demarrer() async {
        guard await Self.autoriserMicro() else {
            echouer("Accès au micro refusé. Ouvre Réglages Système › Confidentialité et sécurité › Micro, puis coche Meeting Note.")
            return
        }
        do {
            let n = try DossierNote.creer(dans: DossierNote.racineParDefaut, debut: Date(), source: source, appli: appli)
            note = n
            garderNotes() // tapées pendant le démarrage
            let em = try EcrivainCAF(url: n.url.appendingPathComponent(DossierNote.pisteMicro))
            ecrivains = [em]
            let m = CaptureMicro(ecrivain: em)
            m.surNiveau = { v in Task { @MainActor in ControleurEnregistrement.shared.niveau = v } }
            m.surErreur = { msg in Task { @MainActor in journal(msg) } }
            m.surPerte = { Task { @MainActor in ControleurEnregistrement.shared.microPerdu() } }
            micro = m
            try m.demarrer()
            chrono.demarrer(Date())
            sonOrdinateurActif = false
            if Reglages.shared.sonOrdinateur {
                let es = try EcrivainCAF(url: n.url.appendingPathComponent(DossierNote.pisteSysteme))
                let s = CaptureSysteme(ecrivain: es)
                s.surErreur = { msg in Task { @MainActor in journal(msg) } }
                // La création du tap peut attendre l'autorisation de macOS : le micro tourne déjà,
                // on comble l'écart par du silence pour que les deux pistes restent synchrones.
                s.avantLecture = { es.completerJusqua(echantillons: em.echantillonsEcrits) }
                s.surPerte = { Task { @MainActor in ControleurEnregistrement.shared.sonOrdinateurPerdu() } }
                // Après un trou de capture du micro (changement d'AirPods), on le recale sur le son de l'ordinateur.
                m.avantLecture = { em.completerJusqua(echantillons: es.echantillonsEcrits) }
                do {
                    try s.demarrer()
                    systeme = s
                    ecrivains.append(es)
                    sonOrdinateurActif = true
                    journal("son de l'ordinateur à \(Int(s.cadenceReelle)) Hz")
                } catch {
                    try? es.fermer()
                    try? FileManager.default.removeItem(at: n.url.appendingPathComponent(DossierNote.pisteSysteme))
                    journal("son de l'ordinateur indisponible : \(error.localizedDescription)")
                    Notifications.shared.envoyer(titre: "Son de l'ordinateur indisponible", texte: "Seul le micro est enregistré.")
                }
            }
            minuterie = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                Task { @MainActor in ControleurEnregistrement.shared.synchroniser() }
            }
            journal("enregistrement démarré : \(n.url.lastPathComponent) (son de l'ordinateur : \(sonOrdinateurActif ? "oui" : "non"))")
            if Reglages.shared.rappel {
                Notifications.shared.envoyer(titre: "Enregistrement lancé", texte: "Préviens que tu enregistres.")
            }
            // Pause demandée pendant le démarrage : on l'applique maintenant.
            if machine.etat == .pause { suspendre() }
        } catch {
            echouer("Impossible de démarrer : \(error.localizedDescription)")
        }
    }

    private func suspendre() {
        guard micro != nil else { return }
        micro?.arreter()
        systeme?.arreter()
        niveau = 0
        aligner()
        synchroniser()
        chrono.suspendre(Date())
        journal("pause")
    }

    private func reprendre() {
        guard let micro else { return }
        do {
            try micro.demarrer()
        } catch {
            // Sans micro, on termine proprement : tout ce qui est déjà enregistré est gardé.
            journal("reprise impossible (micro) : \(error.localizedDescription)")
            Notifications.shared.envoyer(titre: "Micro indisponible", texte: "L'enregistrement est terminé et sauvegardé.")
            basculerEnregistrement()
            return
        }
        chrono.reprendre(Date())
        if let s = systeme {
            do {
                try s.demarrer()
            } catch {
                journal("reprise du son de l'ordinateur impossible : \(error.localizedDescription)")
                sonOrdinateurPerdu()
            }
        }
        journal("reprise")
    }

    /// Le micro ne revient pas (3 essais) : on termine et on sauve.
    func microPerdu() {
        guard etat == .enregistrement || etat == .pause else { return }
        journal("ERREUR micro perdu pendant l'enregistrement : arrêt et sauvegarde")
        Notifications.shared.envoyer(titre: "Micro perdu", texte: "L'enregistrement est terminé et sauvegardé.")
        basculerEnregistrement()
    }

    /// Le son de l'ordinateur ne revient pas : on continue avec le micro seul (la piste est complétée de silence).
    func sonOrdinateurPerdu() {
        guard systeme != nil else { return }
        systeme?.liberer()
        systeme = nil
        sonOrdinateurActif = false
        Notifications.shared.envoyer(titre: "Son de l'ordinateur perdu", texte: "L'enregistrement continue avec le micro seul.")
    }

    private func terminer() async {
        await demarrage?.value
        minuterie?.invalidate()
        minuterie = nil
        micro?.liberer()
        systeme?.liberer()
        aligner()
        for e in ecrivains { try? e.fermer() }
        chrono.suspendre(Date())
        let n = note
        micro = nil; systeme = nil; ecrivains = []; note = nil; niveau = 0
        notes = "" // après note = nil : le fichier de la note terminée n'est pas touché
        enregistreUnAppel = false; source = .enregistrement; appli = nil
        if let n {
            journal("enregistrement terminé : \(n.url.lastPathComponent), \(Int(chrono.duree(Date()))) s")
            await Self.finaliser(n)
            derniereNote = n.url
            ServiceTraitement.shared.ajouter(n.url)
        }
        machine.finalisationTerminee()
        etat = machine.etat
        ServiceTraitement.shared.relancer()
    }

    private func echouer(_ message: String) {
        journal("ERREUR \(message)")
        minuterie?.invalidate(); minuterie = nil
        micro?.liberer(); systeme?.liberer()
        for e in ecrivains { try? e.fermer() }
        micro = nil; systeme = nil; ecrivains = []; niveau = 0
        // Fiche relue au moment d'écrire : un rangement ou un titre posé pendant l'enregistrement est gardé.
        if let n = note { _ = try? n.modifier { $0.etat = .echec; $0.erreur = message } }
        note = nil
        notes = ""
        enregistreUnAppel = false; source = .enregistrement; appli = nil
        machine.echec(message)
        etat = machine.etat
        Notifications.shared.envoyer(titre: "Enregistrement impossible", texte: message)
    }

    private func garderNotes() {
        guard let note else { return }
        do {
            try NotesPerso.ecrire(notes, dans: note.url)
        } catch {
            journal("ERREUR notes non enregistrées : \(error.localizedDescription)")
        }
    }

    /// Les deux pistes gardent la même longueur à chaque pause : elles restent synchrones au mixage.
    private func aligner() {
        let max = ecrivains.map(\.echantillonsEcrits).max() ?? 0
        for e in ecrivains { e.completerJusqua(echantillons: max) }
    }

    private func synchroniser() {
        let liste = ecrivains
        DispatchQueue.global(qos: .utility).async {
            for e in liste { try? e.synchroniser() }
        }
        if let err = liste.compactMap(\.erreur).first, etat == .enregistrement || etat == .pause {
            journal("ERREUR écriture : \(err.localizedDescription)")
            Notifications.shared.envoyer(titre: "Écriture impossible", texte: "Disque plein ? L'enregistrement est arrêté ; ce qui précède est sauvegardé.")
            basculerEnregistrement()
        }
    }

    // MARK: finalisation et récupération

    /// Mélange les pistes en `audio.m4a` et passe la note à « à traiter ».
    nonisolated static func finaliser(_ n: DossierNote) async {
        let pistes = [DossierNote.pisteMicro, DossierNote.pisteSysteme].map { n.url.appendingPathComponent($0) }
        let sortie = n.url.appendingPathComponent(DossierNote.audio)
        // Fiche relue au moment d'écrire (le mixage peut durer) : un rangement fait entre-temps est gardé.
        do {
            try await Mixeur.mixer(pistes: pistes, vers: sortie)
            let f = try AVAudioFile(forReading: sortie)
            let duree = Double(f.length) / f.fileFormat.sampleRate
            _ = try? n.modifier { $0.duree = duree; $0.etat = .aTraiter }
        } catch {
            let message = "Mixage impossible : \(error.localizedDescription)"
            _ = try? n.modifier { $0.etat = .echec; $0.erreur = message }
            journal("ERREUR mixage \(n.url.lastPathComponent) : \(error.localizedDescription)")
        }
    }

    /// Au lancement : toute note restée « en enregistrement » vient d'un plantage ou d'une coupure. On la sauve.
    func recupererInterrompus() {
        let racine = DossierNote.racineParDefaut
        guard let dossiers = try? FileManager.default.contentsOfDirectory(at: racine, includingPropertiesForKeys: nil) else { return }
        for d in dossiers {
            guard let n = try? DossierNote.ouvrir(d), n.meta.etat == .enregistrement else { continue }
            let secondes = (try? EcrivainCAF.duree(d.appendingPathComponent(DossierNote.pisteMicro))) ?? 0
            journal("récupération de \(d.lastPathComponent) : \(Int(secondes)) s sur le disque")
            Task {
                let n = (try? n.modifier { $0.erreur = "Enregistrement interrompu (plantage ou coupure), récupéré au lancement." }) ?? n
                await Self.finaliser(n)
                ServiceTraitement.shared.ajouter(n.url)
                Notifications.shared.envoyer(titre: "Enregistrement récupéré", texte: "\(Int(secondes / 60)) min \(Int(secondes) % 60) s sauvées après une interruption.")
            }
        }
    }

    // MARK: raccourcis

    func installerRaccourcis() {
        let r = Reglages.shared
        let a = RaccourcisGlobaux.shared.enregistrer(id: 1, raccourci: r.raccourciEnregistrement) { ControleurEnregistrement.shared.basculerEnregistrement() }
        let b = RaccourcisGlobaux.shared.enregistrer(id: 2, raccourci: r.raccourciPause) { ControleurEnregistrement.shared.basculerPause() }
        journal("raccourcis \(r.raccourciEnregistrement) : \(a ? "ok" : "PRIS"), \(r.raccourciPause) : \(b ? "ok" : "PRIS")")
        if !a || !b {
            Notifications.shared.envoyer(titre: "Raccourci déjà utilisé", texte: "Une autre appli utilise \(!a ? r.raccourciEnregistrement.description : r.raccourciPause.description). Choisis-en un autre dans les réglages.")
        }
    }

    func suspendreRaccourcis() {
        RaccourcisGlobaux.shared.retirer(id: 1)
        RaccourcisGlobaux.shared.retirer(id: 2)
    }

    // MARK: autorisation

    nonisolated static func autoriserMicro() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }
}
