// Essai : capte le son de l'ordinateur (tout ce qui sort des haut-parleurs) par un « process tap » Core Audio
// (macOS 14.2+), pendant N secondes, et l'écrit dans un fichier CAF. Imprime le niveau moyen.
// Usage : capter-systeme <sortie.caf> <secondes>
import AVFoundation
import CoreAudio
import Foundation

func verifier(_ st: OSStatus, _ quoi: String) {
    if st != noErr {
        FileHandle.standardError.write("ERREUR \(quoi): \(st)\n".data(using: .utf8)!)
        exit(1)
    }
}

func sortieParDefautUID() -> String {
    var adr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var dev = AudioObjectID(0)
    var taille = UInt32(MemoryLayout<AudioObjectID>.size)
    verifier(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &adr, 0, nil, &taille, &dev), "sortie par défaut")
    adr.mSelector = kAudioDevicePropertyDeviceUID
    var uid: Unmanaged<CFString>?
    taille = UInt32(MemoryLayout<CFString?>.size)
    verifier(AudioObjectGetPropertyData(dev, &adr, 0, nil, &taille, &uid), "UID sortie")
    return uid!.takeRetainedValue() as String
}

let args = CommandLine.arguments
guard args.count == 3, let secondes = Double(args[2]) else { print("usage: capter-systeme <sortie.caf> <secondes>"); exit(2) }

let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
desc.isPrivate = true
desc.muteBehavior = .unmuted
var tap = AudioObjectID(kAudioObjectUnknown)
verifier(AudioHardwareCreateProcessTap(desc, &tap), "création du tap")

var adr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
var asbd = AudioStreamBasicDescription()
var taille = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
verifier(AudioObjectGetPropertyData(tap, &adr, 0, nil, &taille, &asbd), "format du tap")
let format = AVAudioFormat(streamDescription: &asbd)!
print("format du tap : \(format)")

let sortieUID = sortieParDefautUID()
let agregat: [String: Any] = [
    kAudioAggregateDeviceNameKey: "Essai Notes Réunion",
    kAudioAggregateDeviceUIDKey: UUID().uuidString,
    kAudioAggregateDeviceMainSubDeviceKey: sortieUID,
    kAudioAggregateDeviceIsPrivateKey: true,
    kAudioAggregateDeviceIsStackedKey: false,
    kAudioAggregateDeviceTapAutoStartKey: true,
    kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: sortieUID]],
    kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
]
var agg = AudioObjectID(kAudioObjectUnknown)
verifier(AudioHardwareCreateAggregateDevice(agregat as CFDictionary, &agg), "périphérique agrégé")

let fichier = try AVAudioFile(forWriting: URL(fileURLWithPath: args[1]), settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: format.isInterleaved)
nonisolated(unsafe) var sommeCarres = 0.0
nonisolated(unsafe) var echantillons = 0
let file = DispatchQueue(label: "tap")
var proc: AudioDeviceIOProcID?
verifier(AudioDeviceCreateIOProcIDWithBlock(&proc, agg, file) { _, entree, _, _, _ in
    guard let buf = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: entree, deallocator: nil) else { return }
    try? fichier.write(from: buf)
    let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: entree))
    for b in abl {
        guard let p = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
        let n = Int(b.mDataByteSize) / MemoryLayout<Float>.size
        for i in 0..<n { sommeCarres += Double(p[i] * p[i]) }
        echantillons += n
    }
}, "IOProc")
verifier(AudioDeviceStart(agg, proc), "démarrage")
print("capture \(secondes) s…")
Thread.sleep(forTimeInterval: secondes)
AudioDeviceStop(agg, proc)
AudioDeviceDestroyIOProcID(agg, proc!)
AudioHardwareDestroyAggregateDevice(agg)
AudioHardwareDestroyProcessTap(tap)
let rms = echantillons > 0 ? (sommeCarres / Double(echantillons)).squareRoot() : 0
print(String(format: "échantillons %d, niveau RMS %.5f (%.1f dBFS)", echantillons, rms, 20 * log10(max(rms, 1e-10))))
