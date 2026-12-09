import CoreAudio
import Darwin
import NotesCore

/// Lit la liste des processus connus de Core Audio (qui utilise le micro, qui joue du son).
enum ListeProcessusAudio {
    static func lire() -> [ProcessusAudio] {
        var adr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var taille: UInt32 = 0
        let systeme = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(systeme, &adr, 0, nil, &taille) == noErr, taille > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(taille) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(systeme, &adr, 0, nil, &taille, &ids) == noErr else { return [] }
        return ids.map { obj in
            let pid = Int32(entier(obj, kAudioProcessPropertyPID))
            return ProcessusAudio(pid: pid, identifiant: identifiant(obj), nom: nom(pid), micro: entier(obj, kAudioProcessPropertyIsRunningInput) != 0)
        }
    }

    private static func entier(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> UInt32 {
        var adr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var v: UInt32 = 0
        var taille = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(obj, &adr, 0, nil, &taille, &v) == noErr ? v : 0
    }

    private static func identifiant(_ obj: AudioObjectID) -> String {
        var adr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var v: Unmanaged<CFString>?
        var taille = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(obj, &adr, 0, nil, &taille, &v) == noErr, let s = v else { return "" }
        return s.takeRetainedValue() as String
    }

    private static func nom(_ pid: Int32) -> String {
        var buf = [CChar](repeating: 0, count: 256)
        guard proc_name(pid, &buf, UInt32(buf.count)) > 0 else { return "" }
        return String(cString: buf)
    }
}
