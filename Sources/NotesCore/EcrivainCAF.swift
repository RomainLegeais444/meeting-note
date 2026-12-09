import Foundation

/// Écrit un fichier CAF PCM 16 bits, 16 kHz, mono, au fil de l'eau.
/// L'en-tête annonce une taille de données « inconnue » (-1, permis par la norme CAF) :
/// un fichier jamais fermé (plantage, coupure) reste lisible jusqu'au dernier octet écrit.
/// Sûr entre fils d'exécution (verrou interne).
public final class EcrivainCAF: @unchecked Sendable {
    public static let frequence = 16000
    static let tailleEntete: UInt64 = 68
    static let positionTailleDonnees: UInt64 = 56

    private let handle: FileHandle
    private let verrou = NSLock()
    private var ecrits = 0
    private var ferme = false

    private var _erreur: Error?

    public var echantillonsEcrits: Int {
        verrou.lock(); defer { verrou.unlock() }
        return ecrits
    }

    public init(url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: Self.entete(tailleDonnees: -1)) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    /// Ajoute des échantillons (écriture immédiate dans le fichier).
    public func ajouter(_ echantillons: [Int16]) {
        guard !echantillons.isEmpty else { return }
        verrou.lock(); defer { verrou.unlock() }
        guard !ferme, _erreur == nil else { return }
        do {
            // Little-endian natif sur Apple Silicon, comme annoncé dans l'en-tête.
            try echantillons.withUnsafeBufferPointer { p in try handle.write(contentsOf: Data(buffer: p)) }
            ecrits += echantillons.count
        } catch {
            _erreur = error // disque plein, disque retiré… : on cesse d'écrire, le contrôleur réagit
        }
    }

    /// Ajoute du silence jusqu'à atteindre `echantillons` (sert à garder deux pistes alignées).
    public func completerJusqua(echantillons cible: Int) {
        let manque = cible - echantillonsEcrits
        if manque > 0 { ajouter([Int16](repeating: 0, count: manque)) }
    }

    /// Force l'écriture sur le disque (appelée toutes les 2 s pendant l'enregistrement).
    /// Hors verrou : les rappels audio ne sont jamais bloqués par l'écriture physique sur le disque.
    public func synchroniser() throws {
        verrou.lock()
        let fd = ferme ? -1 : handle.fileDescriptor
        verrou.unlock()
        if fd >= 0, fsync(fd) != 0, errno != EBADF {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    /// Première erreur d'écriture (disque plein…) ; plus rien n'est écrit ensuite.
    public var erreur: Error? {
        verrou.lock(); defer { verrou.unlock() }
        return _erreur
    }

    /// Inscrit la vraie taille des données dans l'en-tête puis ferme.
    public func fermer() throws {
        verrou.lock(); defer { verrou.unlock() }
        guard !ferme else { return }
        ferme = true
        try handle.seek(toOffset: Self.positionTailleDonnees)
        try handle.write(contentsOf: Self.grosBoutiste(Int64(4 + ecrits * 2)))
        try handle.synchronize()
        try handle.close()
    }

    /// Durée lisible d'un fichier écrit par cette classe, fermé ou non (récupération après plantage).
    public static func duree(_ url: URL) throws -> TimeInterval {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let taille = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        guard taille >= tailleEntete else { return 0 }
        return Double((taille - tailleEntete) / 2) / Double(frequence)
    }

    static func entete(tailleDonnees: Int64) -> Data {
        var d = Data()
        d.append(contentsOf: Array("caff".utf8))
        d.append(grosBoutiste(UInt16(1)))       // version
        d.append(grosBoutiste(UInt16(0)))       // drapeaux
        d.append(contentsOf: Array("desc".utf8))
        d.append(grosBoutiste(Int64(32)))
        d.append(grosBoutiste(Double(frequence).bitPattern))
        d.append(contentsOf: Array("lpcm".utf8))
        d.append(grosBoutiste(UInt32(2)))       // kCAFLinearPCMFormatFlagIsLittleEndian, entiers signés
        d.append(grosBoutiste(UInt32(2)))       // octets par paquet
        d.append(grosBoutiste(UInt32(1)))       // images par paquet
        d.append(grosBoutiste(UInt32(1)))       // canaux
        d.append(grosBoutiste(UInt32(16)))      // bits par canal
        d.append(contentsOf: Array("data".utf8))
        d.append(grosBoutiste(tailleDonnees))   // -1 = jusqu'à la fin du fichier
        d.append(grosBoutiste(UInt32(0)))       // compteur d'éditions
        return d
    }

    static func grosBoutiste<T: FixedWidthInteger>(_ v: T) -> Data {
        withUnsafeBytes(of: v.bigEndian) { Data($0) }
    }
}
