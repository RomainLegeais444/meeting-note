import AppKit
import NotesCore
import UserNotifications

/// Notifications : rappel au démarrage, appel détecté (avec bouton « Enregistrer »), récupération.
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifications()
    static let categorieAppel = "APPEL"
    static let actionEnregistrer = "ENREGISTRER"
    static let categorieNote = "NOTE"

    private var centre: UNUserNotificationCenter { .current() }

    func preparer() {
        centre.delegate = self
        let enregistrer = UNNotificationAction(identifier: Self.actionEnregistrer, title: "Enregistrer", options: [])
        centre.setNotificationCategories([UNNotificationCategory(identifier: Self.categorieAppel, actions: [enregistrer], intentIdentifiers: [])])
        centre.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func envoyer(titre: String, texte: String, categorie: String? = nil, identifiant: String = UUID().uuidString, info: [String: String] = [:]) {
        let c = UNMutableNotificationContent()
        c.title = titre
        c.body = texte
        c.userInfo = info
        if let cat = categorie { c.categoryIdentifier = cat }
        centre.add(UNNotificationRequest(identifier: identifiant, content: c, trigger: nil))
    }

    func retirer(identifiant: String) {
        centre.removeDeliveredNotifications(withIdentifiers: [identifiant])
    }

    // L'appli vit dans la barre des menus : afficher même quand elle est « active ».
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let cat = response.notification.request.content.categoryIdentifier
        let info = response.notification.request.content.userInfo
        // « Note prête » ou « Note non rédigée » : on ouvre la note (ou son dossier si la page n'existe pas).
        if cat == Self.categorieNote, let chemin = info["note"] as? String {
            let id = URL(fileURLWithPath: chemin, isDirectory: true).lastPathComponent
            await MainActor.run { FenetreBibliotheque.shared.ouvrir(note: id) }
            return
        }
        guard cat == Self.categorieAppel,
              response.actionIdentifier == Self.actionEnregistrer || response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let appli = info["appli"] as? String
        await MainActor.run { ControleurEnregistrement.shared.enregistrerAppel(appli: appli) }
    }
}
