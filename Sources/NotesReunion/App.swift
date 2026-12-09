import AppKit
import NotesCore
import SwiftUI

@main
struct NotesReunionApp: App {
    @NSApplicationDelegateAdaptor(Delegue.self) private var delegue

    var body: some Scene {
        // L'interface vit dans la barre des menus (BarreDesMenus) ; SwiftUI exige au moins une scène.
        Settings { EmptyView() }
    }
}

final class Delegue: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        journal("lancement de Lib Meeting Notes")
        Notifications.shared.preparer()
        MainActor.assumeIsolated {
            BarreDesMenus.shared.installer()
            ControleurEnregistrement.shared.recupererInterrompus()
            ControleurEnregistrement.shared.installerRaccourcis()
            DetecteurAppel.shared.demarrer()
            ServiceTraitement.shared.demarrer()
            Importeur.shared.demarrer()
            // Ouverte à la main (Finder, Launchpad, Spotlight) : on montre la bibliothèque.
            // Pas à l'ouverture de session, ni quand un lien notes-reunion:// la lance.
            if Self.lanceeParUtilisateur() { FenetreBibliotheque.shared.ouvrir(note: nil) }
        }
    }

    /// Clic sur l'icône alors que l'appli tourne déjà (barre des menus seule, aucune fenêtre visible).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { FenetreBibliotheque.shared.ouvrir(note: nil) }
        return false
    }

    private static func lanceeParUtilisateur() -> Bool {
        guard let evt = NSAppleEventManager.shared().currentAppleEvent,
              evt.eventID == AEEventID(kAEOpenApplication) else { return false }
        return evt.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue != OSType(keyAELaunchedAsLogInItem)
    }

    /// Commandes externes (Raccourcis, Stream Deck, tests) : notes-reunion://basculer, ://pause, ://panneau, ://reglages, ://bibliotheque[?note=<dossier>], ://importer, ://ouverture-session?activer=oui|non, ://relancer?note=<dossier>
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            for url in urls where url.scheme == "notes-reunion" {
                switch url.host {
                case "basculer":
                    let c = ControleurEnregistrement.shared
                    let demarre = c.etat == .repos || c.estEnErreur
                    c.basculerEnregistrement()
                    // Un lien peut venir d'ailleurs : un démarrage par lien est toujours signalé.
                    if demarre && !Reglages.shared.rappel {
                        Notifications.shared.envoyer(titre: "Enregistrement lancé par un lien", texte: "Lib Meeting Notes enregistre. ⌥⌘R pour arrêter.")
                    }
                case "pause": ControleurEnregistrement.shared.basculerPause()
                case "panneau": BarreDesMenus.shared.ouvrir()
                case "reglages": FenetreReglages.shared.ouvrir()
                case "bibliotheque":
                    let note = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "note" }?.value
                    FenetreBibliotheque.shared.ouvrir(note: note)
                case "importer": Importeur.shared.choisirFichiers()
                case "exporter":
                    // notes-reunion://exporter?note=<dossier>&format=slides|note&vers=/chemin/fichier.pdf
                    let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                    let v = { (n: String) in q.first { $0.name == n }?.value }
                    guard let note = v("note"), let vers = v("vers"), vers.hasSuffix(".pdf") else { break }
                    FenetreBibliotheque.shared.ouvrir(note: note)
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(4)) // chargement de la page et des schémas
                        await PageNote.courante?.exporterSansPanneau(vers: URL(fileURLWithPath: vers), slides: v("format") == "slides")
                    }
                case "ouverture-session":
                    let v = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "activer" }?.value
                    Reglages.shared.ouvertureSession = v == "oui"
                case "relancer":
                    let note = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "note" }?.value
                    if let note, !note.contains("/") { ServiceTraitement.shared.relancerNote(note) }
                default: journal("commande inconnue : \(url)")
                }
            }
        }
    }

    /// Quitter pendant un enregistrement : on termine proprement d'abord (rien n'est perdu).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let c = ControleurEnregistrement.shared
            guard c.etat == .enregistrement || c.etat == .pause || c.etat == .finalisation else { return .terminateNow }
            if c.etat != .finalisation { c.basculerEnregistrement() }
            Task { @MainActor in
                let limite = Date().addingTimeInterval(60) // au pire, la récupération au lancement prend le relais
                while c.etat == .finalisation, Date() < limite { try? await Task.sleep(for: .milliseconds(100)) }
                NSApp.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }
}

enum IconeEtat {
    static func image(_ etat: EtatEnregistreur) -> NSImage {
        let (nom, couleur, texte): (String, NSColor?, String) = switch etat {
        case .repos: ("mic", nil, "Prêt")
        case .enregistrement: ("record.circle.fill", .systemRed, "Enregistrement")
        case .pause: ("pause.circle.fill", .systemOrange, "En pause")
        case .finalisation: ("arrow.triangle.2.circlepath", nil, "Traitement")
        case .erreur: ("exclamationmark.triangle.fill", .systemYellow, "Erreur")
        }
        var config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        if let c = couleur { config = config.applying(NSImage.SymbolConfiguration(paletteColors: [c])) }
        let img = NSImage(systemSymbolName: nom, accessibilityDescription: texte)!.withSymbolConfiguration(config)!
        img.isTemplate = couleur == nil
        return img
    }
}
