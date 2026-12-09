import Foundation
import NotesCore
import ServiceManagement

/// Réglages de l'appli (UserDefaults).
@MainActor
final class Reglages: ObservableObject {
    static let shared = Reglages()
    private let d = UserDefaults.standard

    @Published var rappel: Bool { didSet { d.set(rappel, forKey: "rappel") } }
    @Published var sonOrdinateur: Bool { didSet { d.set(sonOrdinateur, forKey: "sonOrdinateur") } }
    @Published var detectionAppel: Bool { didSet { d.set(detectionAppel, forKey: "detectionAppel") } }
    @Published var raccourciEnregistrement: Raccourci { didSet { sauver(raccourciEnregistrement, "raccourciEnregistrement") } }
    @Published var raccourciPause: Raccourci { didSet { sauver(raccourciPause, "raccourciPause") } }

    private init() {
        d.register(defaults: ["rappel": true, "sonOrdinateur": true, "detectionAppel": true])
        rappel = d.bool(forKey: "rappel")
        sonOrdinateur = d.bool(forKey: "sonOrdinateur")
        detectionAppel = d.bool(forKey: "detectionAppel")
        raccourciEnregistrement = Self.lire("raccourciEnregistrement") ?? .enregistrementParDefaut
        raccourciPause = Self.lire("raccourciPause") ?? .pauseParDefaut
    }

    /// Lancement à l'ouverture de session (élément de connexion de macOS, rien à stocker de notre côté).
    var ouvertureSession: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                journal("ouverture à la session : \(newValue ? "activée" : "désactivée")")
            } catch {
                journal("ERREUR ouverture à la session : \(error.localizedDescription)")
            }
        }
    }

    private func sauver(_ r: Raccourci, _ cle: String) {
        d.set(try? JSONEncoder().encode(r), forKey: cle)
    }

    private static func lire(_ cle: String) -> Raccourci? {
        UserDefaults.standard.data(forKey: cle).flatMap { try? JSONDecoder().decode(Raccourci.self, from: $0) }
    }
}
