import AVFoundation
import CoreAudio
import NotesCore

/// Capte le son de l'ordinateur (voix des participants d'une visio ou d'un appel) par un « process tap »
/// Core Audio global, mono, relié à un périphérique agrégé privé. Recréé si la sortie par défaut change.
final class CaptureSysteme {
    private let ecrivain: EcrivainCAF
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var agregat = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private var reechantillonneur: Reechantillonneur?
    private let file = DispatchQueue(label: "studio.liberum.notesreunion.systeme", qos: .userInitiated)
    private var ecouteSortie: AudioObjectPropertyListenerBlock?
    /// Vrai entre `demarrer` et `arreter` demandés par le contrôleur.
    private var voulu = false
    var surErreur: ((String) -> Void)?
    /// Le son de l'ordinateur n'a pas pu repartir après 3 essais.
    var surPerte: (() -> Void)?
    /// Appelé juste avant le premier échantillon : sert à aligner cette piste sur celle du micro.
    var avantLecture: (() -> Void)?
    private(set) var cadenceReelle: Double = 0

    init(ecrivain: EcrivainCAF) {
        self.ecrivain = ecrivain
    }

    func demarrer() throws {
        voulu = true
        do {
            try lancer()
        } catch {
            couper()
            throw error
        }
        surveillerSortie()
    }

    private func lancer() throws {
        let desc = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        try verifier(AudioHardwareCreateProcessTap(desc, &tap), "création du tap")

        let sortieUID = try Self.sortieParDefautUID()
        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Lib Meeting Notes",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: sortieUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: sortieUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        try verifier(AudioHardwareCreateAggregateDevice(config as CFDictionary, &agregat), "périphérique agrégé")

        // Le tap annonce 48 kHz même quand la sortie tourne à 44,1 kHz (mesuré : 44 100 images/s livrées).
        // La vraie cadence est celle du périphérique agrégé.
        var adr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var asbd = AudioStreamBasicDescription()
        var taille = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try verifier(AudioObjectGetPropertyData(tap, &adr, 0, nil, &taille, &asbd), "format du tap")
        adr.mSelector = kAudioDevicePropertyNominalSampleRate
        var cadence: Float64 = 0
        taille = UInt32(MemoryLayout<Float64>.size)
        if AudioObjectGetPropertyData(agregat, &adr, 0, nil, &taille, &cadence) == noErr, cadence > 0 {
            asbd.mSampleRate = cadence
        }
        guard let format = AVAudioFormat(streamDescription: &asbd) else { throw erreur("format du tap illisible") }
        cadenceReelle = format.sampleRate
        let r = try Reechantillonneur(source: format)
        reechantillonneur = r
        let ecrivain = self.ecrivain
        try verifier(AudioDeviceCreateIOProcIDWithBlock(&proc, agregat, file) { _, entree, _, _, _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: entree, deallocator: nil) else { return }
            ecrivain.ajouter(r.convertir(buffer))
        }, "lecture du tap")
        avantLecture?()
        try verifier(AudioDeviceStart(agregat, proc), "démarrage")
    }

    func arreter() {
        voulu = false
        couper()
    }

    /// Détruit tout ce qui existe (même après un démarrage raté à mi-chemin) : aucune fuite Core Audio.
    private func couper() {
        if let p = proc {
            AudioDeviceStop(agregat, p)
            AudioDeviceDestroyIOProcID(agregat, p)
        }
        proc = nil
        file.sync {}
        if let r = reechantillonneur { ecrivain.ajouter(r.vider()) }
        reechantillonneur = nil
        if agregat != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(agregat) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        agregat = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    func liberer() {
        arreter()
        if let b = ecouteSortie {
            var adr = Self.adresseSortie
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &adr, .main, b)
        }
        ecouteSortie = nil
    }

    // Casque ou AirPods branchés : le périphérique agrégé suit l'ancienne sortie, on le recrée.
    private func surveillerSortie() {
        guard ecouteSortie == nil else { return }
        let bloc: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.redemarrer(essai: 1)
        }
        var adr = Self.adresseSortie
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &adr, .main, bloc)
        ecouteSortie = bloc
    }

    private func redemarrer(essai: Int) {
        guard voulu else { return }
        couper()
        do {
            try lancer()
            if essai > 1 { surErreur?("son de l'ordinateur rétabli (essai \(essai))") }
        } catch {
            couper()
            surErreur?("son de l'ordinateur : redémarrage raté (essai \(essai)) : \(error.localizedDescription)")
            if essai < 3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.redemarrer(essai: essai + 1) }
            } else {
                surPerte?()
            }
        }
    }

    private static var adresseSortie = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    private static func sortieParDefautUID() throws -> String {
        var adr = adresseSortie
        var dev = AudioObjectID(0)
        var taille = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &adr, 0, nil, &taille, &dev) == noErr else {
            throw NSError(domain: "NotesReunion", code: 20, userInfo: [NSLocalizedDescriptionKey: "Aucune sortie audio."])
        }
        adr.mSelector = kAudioDevicePropertyDeviceUID
        var uid: Unmanaged<CFString>?
        taille = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(dev, &adr, 0, nil, &taille, &uid) == noErr, let u = uid else {
            throw NSError(domain: "NotesReunion", code: 21, userInfo: [NSLocalizedDescriptionKey: "Sortie audio sans identifiant."])
        }
        return u.takeRetainedValue() as String
    }

    private func verifier(_ st: OSStatus, _ quoi: String) throws {
        if st != noErr { throw erreur("\(quoi) (code \(st))") }
    }

    private func erreur(_ m: String) -> NSError {
        NSError(domain: "NotesReunion", code: 22, userInfo: [NSLocalizedDescriptionKey: "Son de l'ordinateur : \(m)"])
    }
}
