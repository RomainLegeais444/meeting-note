import Carbon
import NotesCore

/// Raccourcis clavier globaux par l'API Carbon `RegisterEventHotKey` : aucune autorisation Accessibilité.
final class RaccourcisGlobaux {
    static let shared = RaccourcisGlobaux()

    private var references: [UInt32: EventHotKeyRef] = [:]
    private var actions: [UInt32: () -> Void] = [:]
    private var gestionnaire: EventHandlerRef?
    private let signature: OSType = 0x4E52_4E52 // « NRNR »

    private init() {}

    private func installerGestionnaire() {
        guard gestionnaire == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, evenement, _ -> OSStatus in
            var id = EventHotKeyID()
            let st = GetEventParameter(evenement, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard st == noErr else { return st }
            DispatchQueue.main.async { RaccourcisGlobaux.shared.actions[id.id]?() }
            return noErr
        }, 1, &spec, nil, &gestionnaire)
    }

    /// Rend `false` si la combinaison est déjà prise par une autre appli.
    @discardableResult
    func enregistrer(id: UInt32, raccourci: Raccourci, action: @escaping () -> Void) -> Bool {
        installerGestionnaire()
        retirer(id: id)
        var ref: EventHotKeyRef?
        let st = RegisterEventHotKey(raccourci.codeTouche, raccourci.modificateurs, EventHotKeyID(signature: signature, id: id), GetApplicationEventTarget(), 0, &ref)
        guard st == noErr, let r = ref else { return false }
        references[id] = r
        actions[id] = action
        return true
    }

    func retirer(id: UInt32) {
        if let r = references.removeValue(forKey: id) { UnregisterEventHotKey(r) }
        actions[id] = nil
    }
}
