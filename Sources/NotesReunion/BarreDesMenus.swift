import AppKit
import Combine
import NotesCore
import SwiftUI

/// Icône de la barre des menus (couleur selon l'état) et son panneau.
/// AppKit plutôt que MenuBarExtra : le panneau peut s'ouvrir par programme (notes-reunion://panneau).
@MainActor
final class BarreDesMenus: NSObject {
    static let shared = BarreDesMenus()
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var abonnement: AnyCancellable?

    func installer() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(basculer)
        self.item = item
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView: MenuEnregistreur()
            .environmentObject(ControleurEnregistrement.shared)
            .environmentObject(ServiceTraitement.shared)
            .environmentObject(Reglages.shared))
        // Au repos, une note en cours de traitement montre la roue.
        abonnement = ControleurEnregistrement.shared.$etat
            .combineLatest(ServiceTraitement.shared.$noteEnCours)
            .sink { [weak self] etat, traitement in
                self?.item?.button?.image = IconeEtat.image(etat == .repos && traitement != nil ? .finalisation : etat)
            }
    }

    @objc private func basculer() {
        popover.isShown ? fermer() : ouvrir()
    }

    func ouvrir() {
        guard let bouton = item?.button else { return }
        NSApp.activate()
        popover.show(relativeTo: bouton.bounds, of: bouton, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func fermer() {
        popover.performClose(nil)
    }
}

/// Fenêtre des réglages (gérée à la main : une appli de barre des menus n'a pas de menu « Réglages… »).
@MainActor
final class FenetreReglages {
    static let shared = FenetreReglages()
    private var fenetre: NSWindow?

    func ouvrir() {
        BarreDesMenus.shared.fermer()
        if fenetre == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: VueReglages().environmentObject(Reglages.shared)))
            w.title = "Réglages de Lib Meeting Notes"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            fenetre = w
        }
        NSApp.activate()
        fenetre?.makeKeyAndOrderFront(nil)
    }
}
