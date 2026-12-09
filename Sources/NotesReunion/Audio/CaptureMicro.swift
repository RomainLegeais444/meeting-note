import AVFoundation
import NotesCore

/// Capte le micro par défaut et l'écrit en 16 kHz mono dans un `EcrivainCAF`.
/// Si le périphérique change (AirPods branchés ou retirés), la capture repart toute seule (3 essais).
final class CaptureMicro {
    private var moteur = AVAudioEngine()
    private var reechantillonneur: Reechantillonneur?
    private let ecrivain: EcrivainCAF
    private var observateur: NSObjectProtocol?
    private var tapInstalle = false
    /// Vrai entre `demarrer` et `arreter` demandés par le contrôleur (les redémarrages internes ne le changent pas).
    private var voulu = false
    /// Niveau (0…1) du dernier bloc, pour l'indicateur.
    var surNiveau: ((Float) -> Void)?
    var surErreur: ((String) -> Void)?
    /// Le micro n'a pas pu repartir après 3 essais.
    var surPerte: (() -> Void)?
    /// Appelé juste avant le premier échantillon (démarrage, reprise, redémarrage) : sert à combler un trou.
    var avantLecture: (() -> Void)?

    init(ecrivain: EcrivainCAF) {
        self.ecrivain = ecrivain
    }

    func demarrer() throws {
        voulu = true
        try lancer()
        if observateur == nil {
            observateur = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] note in
                guard let self, self.voulu, (note.object as? AVAudioEngine) === self.moteur else { return }
                self.redemarrer(essai: 1)
            }
        }
    }

    /// Arrête le micro (pause ou fin) : le voyant orange de macOS s'éteint.
    func arreter() {
        voulu = false
        couper()
    }

    func liberer() {
        arreter()
        if let o = observateur { NotificationCenter.default.removeObserver(o) }
        observateur = nil
    }

    private func lancer() throws {
        let entree = moteur.inputNode
        let format = entree.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NSError(domain: "NotesReunion", code: 10, userInfo: [NSLocalizedDescriptionKey: "Aucun micro disponible."])
        }
        let r = try Reechantillonneur(source: format)
        reechantillonneur = r
        avantLecture?()
        entree.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            self.ecrivain.ajouter(r.convertir(buffer))
            if let cb = self.surNiveau, let p = buffer.floatChannelData?[0] {
                var crete: Float = 0
                for i in 0..<Int(buffer.frameLength) { crete = max(crete, abs(p[i])) }
                cb(crete)
            }
        }
        tapInstalle = true
        moteur.prepare()
        do {
            try moteur.start()
        } catch {
            couper() // sinon le tap reste posé et le prochain installTap plante l'appli
            throw error
        }
    }

    private func couper() {
        if tapInstalle {
            moteur.inputNode.removeTap(onBus: 0)
            tapInstalle = false
        }
        moteur.stop()
        if let r = reechantillonneur { ecrivain.ajouter(r.vider()) }
        reechantillonneur = nil
    }

    private func redemarrer(essai: Int) {
        guard voulu else { return }
        couper()
        moteur = AVAudioEngine()
        do {
            try lancer()
            if essai > 1 { surErreur?("micro rétabli (essai \(essai))") }
        } catch {
            surErreur?("micro : redémarrage raté (essai \(essai)) : \(error.localizedDescription)")
            if essai < 3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.redemarrer(essai: essai + 1) }
            } else {
                surPerte?()
            }
        }
    }
}
