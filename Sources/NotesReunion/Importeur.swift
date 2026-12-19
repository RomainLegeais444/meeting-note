import AppKit
import NotesCore
import UniformTypeIdentifiers

/// Import d'audios : bouton « Importer un audio » et dossier iCloud surveillé
/// `iCloud Drive/Meeting Note/À traiter` (mémos vocaux, enregistrements d'appels partagés depuis l'iPhone).
/// Un fichier importé du dossier surveillé est rangé ensuite dans `Meeting Note/Importés`.
@MainActor
final class Importeur {
    static let shared = Importeur()

    private var surveillance = SurveillanceDossier(delaiStable: 10)
    private var minuterie: Timer?
    private var enCours = false

    static var racineICloud: URL? {
        let u = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        guard FileManager.default.fileExists(atPath: u.path) else { return nil }
        let racine = u.appendingPathComponent("Meeting Note", isDirectory: true)
        // Anciens noms de l'appli (« Notes Réunion », puis « Lib Meeting Notes » jusqu'au 19/12/2026) :
        // on déplace le dossier une fois, rien n'est perdu.
        for nom in ["Lib Meeting Notes", "Notes Réunion"] {
            let ancien = u.appendingPathComponent(nom, isDirectory: true)
            if !FileManager.default.fileExists(atPath: racine.path), FileManager.default.fileExists(atPath: ancien.path) {
                try? FileManager.default.moveItem(at: ancien, to: racine)
            }
        }
        return racine
    }
    static var dossierATraiter: URL? { racineICloud?.appendingPathComponent("À traiter", isDirectory: true) }
    static var dossierImportes: URL? { racineICloud?.appendingPathComponent("Importés", isDirectory: true) }

    func demarrer() {
        guard let a = Self.dossierATraiter, let i = Self.dossierImportes else {
            journal("iCloud Drive absent : dossier surveillé désactivé")
            return
        }
        do {
            try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: i, withIntermediateDirectories: true)
        } catch {
            journal("ERREUR dossier iCloud surveillé : \(error.localizedDescription)")
            return
        }
        journal("dossier surveillé : \(a.path)")
        minuterie = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            Task { @MainActor in Importeur.shared.examiner() }
        }
        examiner()
    }

    // MARK: bouton

    func choisirFichiers() {
        let p = NSOpenPanel()
        p.title = "Importer un audio"
        p.prompt = "Importer"
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        p.allowedContentTypes = [.audio, .mpeg4Movie, .quickTimeMovie]
        NSApp.activate()
        guard p.runModal() == .OK else { return }
        for url in p.urls { importer(url, deplacerVers: nil) }
    }

    // MARK: dossier surveillé

    private func examiner() {
        guard !enCours, let a = Self.dossierATraiter, let i = Self.dossierImportes else { return }
        let listing = SurveillanceDossier.lister(a)
        // Fichier iCloud pas encore sur le Mac : on demande son téléchargement, il sera importé une fois complet.
        for nom in listing.keys where SurveillanceDossier.estEnAttenteICloud(nom) {
            let reel = String(nom.dropFirst().dropLast(".icloud".count))
            try? FileManager.default.startDownloadingUbiquitousItem(at: a.appendingPathComponent(reel))
        }
        for nom in surveillance.examiner(listing, maintenant: Date()) {
            importer(a.appendingPathComponent(nom), deplacerVers: i)
        }
    }

    private func importer(_ url: URL, deplacerVers rangement: URL?) {
        enCours = true
        Task {
            let resultat = await Task.detached { () -> Result<DossierNote, Error> in
                Result { try ImportAudio.importer(url) }
            }.value
            enCours = false
            switch resultat {
            case let .success(n):
                journal("importé : \(url.lastPathComponent) → \(n.url.lastPathComponent)")
                if let rangement { Self.ranger(url, dans: rangement) }
                ServiceTraitement.shared.ajouter(n.url)
                ModeleBibliotheque.shared.rafraichir()
            case let .failure(e):
                journal("ERREUR import \(url.lastPathComponent) : \(e.localizedDescription)")
                Notifications.shared.envoyer(titre: "Import impossible", texte: e.localizedDescription)
                if let rangement { Self.ranger(url, dans: rangement) } // ne pas réessayer en boucle
            }
        }
    }

    /// Range l'original dans `Importés` (nom suffixé s'il existe déjà) : il reste dans iCloud, hors de la file.
    private static func ranger(_ url: URL, dans dossier: URL) {
        var cible = dossier.appendingPathComponent(url.lastPathComponent)
        var n = 2
        while FileManager.default.fileExists(atPath: cible.path) {
            cible = dossier.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent) \(n).\(url.pathExtension)")
            n += 1
        }
        do { try FileManager.default.moveItem(at: url, to: cible) } catch { journal("ERREUR rangement \(url.lastPathComponent) : \(error.localizedDescription)") }
    }
}
