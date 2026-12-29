import AppKit
import Foundation
import NotesCore

/// Fait tourner la file de traitement : une note à la fois (8 Go de RAM), jamais pendant un enregistrement,
/// reprises après échec (30 s, 2 min, 10 min), reprise au lancement, journal et notifications.
@MainActor
final class ServiceTraitement: ObservableObject {
    static let shared = ServiceTraitement()

    @Published private(set) var noteEnCours: String?
    @Published private(set) var etapeEnCours: EtapeTraitement?
    @Published private(set) var enAttente = 0
    @Published private(set) var derniereNoteFaite: URL?

    private var file = FileTraitement()
    private var tache: Task<Void, Never>?
    private var reveil: Timer?

    static var dossierAppli: URL { DossierNote.racineParDefaut.deletingLastPathComponent() }
    private var urlFile: URL { Self.dossierAppli.appendingPathComponent("file.json") }

    // MARK: entrée

    func demarrer() {
        installerConsignes()
        file = FileTraitement.charger(urlFile)
        file.reprendreApresLancement()
        // Les notes elles-mêmes font foi : toute note « à traiter » ou interrompue en plein traitement rejoint la file.
        let racine = DossierNote.racineParDefaut
        let dossiers = (try? FileManager.default.contentsOfDirectory(at: racine, includingPropertiesForKeys: nil)) ?? []
        for d in dossiers.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let n = try? DossierNote.ouvrir(d) else { continue }
            if [.aTraiter, .transcription, .synthese].contains(n.meta.etat) { file.ajouter(d.lastPathComponent, maintenant: Date()) }
        }
        for e in file.entrees where !FileManager.default.fileExists(atPath: racine.appendingPathComponent(e.note).path) {
            file.retirer(e.note)
        }
        sauver()
        let web = Bundle.main.resourceURL!.appendingPathComponent("web")
        Task.detached(priority: .utility) {
            var n = 0
            for d in dossiers { if let note = try? DossierNote.ouvrir(d), (try? RenduNote.mettreAJour(note, dossierWeb: web)) == true { n += 1 } }
            if n > 0 { journal("\(n) note(s) remise(s) à la nouvelle mise en page") }
        }
        journal("file de traitement : \(file.entrees.filter { $0.etape == .attente }.count) note(s) en attente")
        relancer()
    }

    /// Une note vient d'être enregistrée (ou récupérée) : elle entre dans la file.
    func ajouter(_ url: URL) {
        guard let n = try? DossierNote.ouvrir(url), n.meta.etat == .aTraiter else { return }
        if file.ajouter(url.lastPathComponent, maintenant: Date()) { journal("en file : \(url.lastPathComponent)") }
        sauver()
        relancer()
    }

    /// Bouton « Relancer » (et notes-reunion://relancer?note=<dossier>) : nouvel essai immédiat, compteur remis à zéro.
    func relancerNote(_ id: String) {
        let url = DossierNote.racineParDefaut.appendingPathComponent(id)
        guard let n = try? DossierNote.ouvrir(url), n.meta.etat != .enregistrement else { return }
        _ = try? n.modifier { $0.etat = .aTraiter; $0.erreur = nil }
        file.relancer(id, maintenant: Date())
        journal("relance demandée : \(id)")
        sauver()
        relancer()
    }

    /// Note mise à la corbeille : elle sort de la file.
    func retirer(_ id: String) {
        file.retirer(id)
        sauver()
    }

    // MARK: boucle

    /// Lance la prochaine note prête, ou programme le réveil pour la prochaine reprise.
    func relancer() {
        reveil?.invalidate()
        reveil = nil
        guard tache == nil else { return }
        // Pendant un enregistrement on ne lance rien : le micro garde toute la machine. La fin d'enregistrement relance.
        let e = ControleurEnregistrement.shared.etat
        guard e == .repos || ControleurEnregistrement.shared.estEnErreur else { return }
        guard let id = file.prochaine(maintenant: Date()) else {
            if let quand = file.prochaineEcheance() {
                reveil = Timer.scheduledTimer(withTimeInterval: max(1, quand.timeIntervalSinceNow), repeats: false) { _ in
                    Task { @MainActor in ServiceTraitement.shared.relancer() }
                }
            }
            return
        }
        tache = Task {
            await traiter(id)
            tache = nil
            relancer()
        }
    }

    private func traiter(_ id: String) async {
        let url = DossierNote.racineParDefaut.appendingPathComponent(id)
        guard let n = try? DossierNote.ouvrir(url) else {
            file.retirer(id)
            sauver()
            return
        }
        file.commencer(id, etape: .transcription)
        noteEnCours = id
        etapeEnCours = .transcription
        sauver()
        let config = configuration()
        let debut = Date()
        journal("traitement de \(id) (essai \((file.entree(id)?.essais ?? 0) + 1))")
        do {
            let fini = try await Task.detached {
                try await ChaineTraitement.traiter(n, config: config) { etape in
                    Task { @MainActor in ServiceTraitement.shared.etapeChangee(id, etape) }
                }
            }.value
            file.reussir(id)
            derniereNoteFaite = fini.url
            journal("note prête : \(id) « \(fini.meta.titre ?? "sans titre") » en \(Int(Date().timeIntervalSince(debut))) s")
            Notifications.shared.envoyer(titre: "Note prête", texte: fini.meta.titre ?? "Ta réunion est rédigée.",
                                         categorie: Notifications.categorieNote, info: ["note": fini.url.path])
        } catch {
            let raison = error.localizedDescription
            let suite = file.echouer(id, raison: raison, reessayable: ChaineTraitement.estReessayable(error), maintenant: Date())
            let transcriptionGardee = FileManager.default.fileExists(atPath: url.appendingPathComponent(DossierNote.transcriptionTexte).path)
            if let actuelle = try? DossierNote.ouvrir(url) {
                _ = try? actuelle.modifier { $0.etat = suite == .echec ? .echec : .aTraiter; $0.erreur = raison }
            }
            if suite == .echec {
                journal("ERREUR échec définitif de \(id) : \(raison)")
                Notifications.shared.envoyer(titre: "Note non rédigée", texte: raison + (transcriptionGardee ? " La transcription est gardée." : ""),
                                             categorie: Notifications.categorieNote, info: ["note": url.path])
            } else {
                let quand = file.entree(id)?.prochainEssai.map { $0.formatted(date: .omitted, time: .shortened) } ?? "bientôt"
                journal("ERREUR \(id) : \(raison) (nouvel essai à \(quand))")
            }
        }
        noteEnCours = nil
        etapeEnCours = nil
        sauver()
    }

    private func etapeChangee(_ id: String, _ etape: EtapeTraitement) {
        guard noteEnCours == id else { return }
        etapeEnCours = etape
        file.commencer(id, etape: etape)
        sauver()
    }

    private func sauver() {
        enAttente = file.entrees.filter { $0.etape == .attente }.count
        do { try file.enregistrer(urlFile) } catch { journal("ERREUR écriture de file.json : \(error.localizedDescription)") }
    }

    // MARK: configuration

    private func configuration() -> ConfigTraitement {
        let modeles = Self.dossierAppli.appendingPathComponent("modeles")
        var transcripteurs: [any Transcripteur] = []
        if let w = TranscripteurWhisper.trouverExecutable() {
            let vad = modeles.appendingPathComponent("ggml-silero-v6.2.0.bin")
            transcripteurs.append(TranscripteurWhisper(
                executable: w, modele: modeles.appendingPathComponent("ggml-large-v3-turbo-q5_0.bin"),
                modeleVAD: FileManager.default.fileExists(atPath: vad.path) ? vad : nil))
        }
        transcripteurs.append(TranscripteurApple())
        let travail = Self.dossierAppli.appendingPathComponent("claude", isDirectory: true)
        try? FileManager.default.createDirectory(at: travail, withIntermediateDirectories: true)
        let travailCodex = Self.dossierAppli.appendingPathComponent("codex", isDirectory: true)
        try? FileManager.default.createDirectory(at: travailCodex, withIntermediateDirectories: true)
        // Claude Code d'abord, Codex s'il est absent ou pas connecté.
        var redacteurs: [any Redacteur] = []
        if let c = ClientClaude.trouver() { redacteurs.append(ClientClaude(executable: c, repertoire: travail)) }
        if let c = ClientCodex.trouver() { redacteurs.append(ClientCodex(executable: c, repertoire: travailCodex)) }
        return ConfigTraitement(
            transcripteurs: transcripteurs,
            redacteur: RedacteurAuChoix(redacteurs) { journal($0) },
            consigne: Self.dossierAppli.appendingPathComponent("modele-synthese.md"),
            consigneMorceau: Self.dossierAppli.appendingPathComponent("modele-morceau.md"),
            dossierWeb: Bundle.main.resourceURL!.appendingPathComponent("web"),
            organisation: { Organisation.charger() },
            journal: { journal($0) })
    }

    /// Les consignes vivent dans Application Support, modifiables sans coder ; copiées depuis l'appli si absentes.
    private func installerConsignes() {
        for nom in ["modele-synthese.md", "modele-morceau.md"] {
            let cible = Self.dossierAppli.appendingPathComponent(nom)
            guard !FileManager.default.fileExists(atPath: cible.path),
                  let source = Bundle.main.url(forResource: (nom as NSString).deletingPathExtension, withExtension: "md") else { continue }
            try? FileManager.default.copyItem(at: source, to: cible)
        }
    }
}
