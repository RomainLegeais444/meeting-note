import Foundation

public enum EtapeTraitement: String, Codable, Sendable {
    case attente, transcription, synthese, echec
}

public struct EntreeFile: Codable, Equatable, Sendable {
    /// Nom du dossier de la note.
    public var note: String
    public var etape: EtapeTraitement
    /// Échecs déjà subis.
    public var essais: Int
    public var prochainEssai: Date?
    public var raison: String?
    public var ajout: Date
}

/// File de traitement persistante (`file.json`) : une note y entre « à traiter », en sort une fois faite.
/// Échec : nouvel essai après 30 s, 2 min puis 10 min ; au 4e échec, la note reste en « échec » (bouton Relancer).
public struct FileTraitement: Codable, Equatable, Sendable {
    public static let delais: [TimeInterval] = [30, 120, 600]

    public private(set) var entrees: [EntreeFile] = []

    public init() {}

    public func entree(_ note: String) -> EntreeFile? { entrees.first { $0.note == note } }

    /// Ajoute une note (sans doublon). Rend vrai si elle a été ajoutée.
    @discardableResult
    public mutating func ajouter(_ note: String, maintenant: Date) -> Bool {
        guard entree(note) == nil else { return false }
        entrees.append(EntreeFile(note: note, etape: .attente, essais: 0, prochainEssai: nil, raison: nil, ajout: maintenant))
        return true
    }

    /// Au lancement : un traitement interrompu (plantage, arrêt) repart de l'attente, sans compter d'échec.
    public mutating func reprendreApresLancement() {
        for i in entrees.indices where entrees[i].etape == .transcription || entrees[i].etape == .synthese {
            entrees[i].etape = .attente
            entrees[i].prochainEssai = nil
        }
    }

    /// La plus ancienne note en attente dont l'heure est venue.
    public func prochaine(maintenant: Date) -> String? {
        entrees.first { $0.etape == .attente && ($0.prochainEssai ?? .distantPast) <= maintenant }?.note
    }

    /// Prochaine heure à laquelle une note en attente devient prête (pour programmer le réveil).
    public func prochaineEcheance() -> Date? {
        entrees.filter { $0.etape == .attente }.compactMap(\.prochainEssai).min()
    }

    public var occupee: Bool { entrees.contains { $0.etape == .transcription || $0.etape == .synthese } }

    public mutating func commencer(_ note: String, etape: EtapeTraitement) {
        modifier(note) { $0.etape = etape }
    }

    public mutating func reussir(_ note: String) {
        entrees.removeAll { $0.note == note }
    }

    /// Enregistre un échec ; rend l'étape qui suit (attente avec délai, ou échec définitif).
    @discardableResult
    public mutating func echouer(_ note: String, raison: String, reessayable: Bool, maintenant: Date) -> EtapeTraitement {
        var etape = EtapeTraitement.echec
        modifier(note) { e in
            e.raison = raison
            if reessayable, e.essais < Self.delais.count {
                e.prochainEssai = maintenant.addingTimeInterval(Self.delais[e.essais])
                e.etape = .attente
            } else {
                e.prochainEssai = nil
                e.etape = .echec
            }
            e.essais += 1
            etape = e.etape
        }
        return etape
    }

    /// Bouton « Relancer » : la note repart de zéro, ajoutée si besoin.
    public mutating func relancer(_ note: String, maintenant: Date) {
        if entree(note) == nil { ajouter(note, maintenant: maintenant); return }
        modifier(note) { e in
            e.etape = .attente
            e.essais = 0
            e.prochainEssai = nil
            e.raison = nil
        }
    }

    public mutating func retirer(_ note: String) {
        entrees.removeAll { $0.note == note }
    }

    private mutating func modifier(_ note: String, _ f: (inout EntreeFile) -> Void) {
        guard let i = entrees.firstIndex(where: { $0.note == note }) else { return }
        f(&entrees[i])
    }

    // MARK: disque

    /// Fichier absent ou illisible : file vide (les notes sont retrouvées par leur `meta.json`).
    public static func charger(_ url: URL) -> FileTraitement {
        guard let d = try? Data(contentsOf: url), let f = try? DossierNote.decodeur.decode(FileTraitement.self, from: d) else {
            return FileTraitement()
        }
        return f
    }

    public func enregistrer(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try DossierNote.encodeur.encode(self).write(to: url, options: .atomic)
    }
}
