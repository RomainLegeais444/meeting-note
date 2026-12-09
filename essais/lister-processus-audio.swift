// Essai : liste les processus connus de Core Audio et s'ils utilisent le micro (entrée) ou le haut-parleur (sortie).
// Usage : lister-processus-audio [--surveiller <secondes>]
import CoreAudio
import Foundation

func prop<T>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector, _ defaut: T) -> T {
    var adr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var taille = UInt32(MemoryLayout<T>.size)
    var valeur = defaut
    let st = AudioObjectGetPropertyData(obj, &adr, 0, nil, &taille, &valeur)
    return st == noErr ? valeur : defaut
}

func bundleID(_ obj: AudioObjectID) -> String {
    var adr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var taille = UInt32(MemoryLayout<CFString?>.size)
    var valeur: Unmanaged<CFString>?
    let st = AudioObjectGetPropertyData(obj, &adr, 0, nil, &taille, &valeur)
    guard st == noErr, let v = valeur?.takeRetainedValue() else { return "?" }
    return v as String
}

func processus() -> [AudioObjectID] {
    var adr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var taille: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &adr, 0, nil, &taille) == noErr else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(taille) / MemoryLayout<AudioObjectID>.size)
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &adr, 0, nil, &taille, &ids)
    return ids
}

func instantane() -> [String] {
    processus().compactMap { p in
        let entree: UInt32 = prop(p, kAudioProcessPropertyIsRunningInput, 0)
        let sortie: UInt32 = prop(p, kAudioProcessPropertyIsRunningOutput, 0)
        guard entree != 0 || sortie != 0 else { return nil }
        let pid: pid_t = prop(p, kAudioProcessPropertyPID, -1)
        return "pid \(pid) \(bundleID(p)) micro=\(entree != 0 ? "OUI" : "non") sortie=\(sortie != 0 ? "OUI" : "non")"
    }
}

let args = CommandLine.arguments
print("processus connus de Core Audio : \(processus().count)")
if args.count == 3, args[1] == "--surveiller", let s = Double(args[2]) {
    var precedent = Set<String>()
    let fin = Date().addingTimeInterval(s)
    while Date() < fin {
        let actuel = Set(instantane())
        for l in actuel.subtracting(precedent) { print("\(Date()) + \(l)") }
        for l in precedent.subtracting(actuel) { print("\(Date()) - \(l)") }
        precedent = actuel
        fflush(stdout)
        Thread.sleep(forTimeInterval: 0.5)
    }
} else {
    let actifs = instantane()
    print("actifs : \(actifs.count)")
    actifs.forEach { print($0) }
}
