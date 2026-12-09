import AVFoundation
import Foundation

/// Une note telle que la bibliothèque l'affiche.
public struct ElementNote: Identifiable, Equatable, Sendable {
    public let id: String
    public let url: URL
    public let meta: MetaNote

    public var titreAffiche: String { meta.titre ?? "Réunion du \(RenduNote.dateLongue(meta.debut))" }
    public var page: URL { url.appendingPathComponent(DossierNote.pageHTML) }
}

public enum Catalogue {
    /// Toutes les notes, la plus récente en premier.
    public static func lister(_ racine: URL = DossierNote.racineParDefaut) -> [ElementNote] {
        let dossiers = (try? FileManager.default.contentsOfDirectory(at: racine, includingPropertiesForKeys: nil)) ?? []
        return dossiers.compactMap { d in
            (try? DossierNote.ouvrir(d)).map { ElementNote(id: d.lastPathComponent, url: d, meta: $0.meta) }
        }.sorted { ($0.meta.debut, $0.id) > ($1.meta.debut, $1.id) }
    }

    /// Texte cherchable d'une note : titre, synthèse et transcription (la transcription sert à retrouver, jamais à lire).
    public static func texteCherchable(_ e: ElementNote) -> String {
        let fichiers = [DossierNote.synthese, DossierNote.transcriptionTexte].compactMap {
            try? String(contentsOf: e.url.appendingPathComponent($0), encoding: .utf8)
        }
        return ([e.titreAffiche, RenduNote.dateLongue(e.meta.debut)] + fichiers).joined(separator: "\n")
    }

    public static func normaliser(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
    }

    /// Tous les mots de la requête présents (casse et accents ignorés). Requête vide : tout correspond.
    public static func correspond(texteNormalise: String, requete: String) -> Bool {
        normaliser(requete).split(whereSeparator: \.isWhitespace).allSatisfy { texteNormalise.contains($0) }
    }
}

/// Import d'un fichier audio (bouton « Importer », dossier iCloud surveillé) : il devient une note « à traiter ».
public enum ImportAudio {
    public static let extensions: Set<String> = ["m4a", "mp3", "wav", "caf", "aac", "aif", "aiff", "flac", "mp4", "mov", "qta", "3gp"]

    public static func estAudio(_ url: URL) -> Bool { extensions.contains(url.pathExtension.lowercased()) }

    /// Copie (ou déplace) le fichier dans une nouvelle note. La date de la note est celle du fichier.
    public static func importer(_ fichier: URL, dans racine: URL = DossierNote.racineParDefaut, deplacer: Bool = false) throws -> DossierNote {
        guard estAudio(fichier) else {
            throw ErreurTranscription.echec("« \(fichier.lastPathComponent) » n'est pas un fichier audio reconnu")
        }
        let attributs = try? FileManager.default.attributesOfItem(atPath: fichier.path)
        let date = (attributs?[.creationDate] as? Date) ?? (attributs?[.modificationDate] as? Date) ?? Date()
        let duree = (try? AVAudioFile(forReading: fichier)).map { Double($0.length) / $0.fileFormat.sampleRate }
        guard let duree, duree > 0 else {
            throw ErreurTranscription.echec("« \(fichier.lastPathComponent) » est illisible ou vide")
        }
        let n = try DossierNote.creer(dans: racine, debut: date, source: .importe)
        let cible = n.url.appendingPathComponent("audio." + fichier.pathExtension.lowercased())
        do {
            if deplacer { try FileManager.default.moveItem(at: fichier, to: cible) } else { try FileManager.default.copyItem(at: fichier, to: cible) }
        } catch {
            try? FileManager.default.removeItem(at: n.url)
            throw error
        }
        var m = n.meta
        m.duree = duree
        m.etat = .aTraiter
        m.titre = nil
        m.appli = fichier.deletingPathExtension().lastPathComponent
        return try n.enregistrer(m)
    }
}

/// Dossier surveillé (iCloud) : un fichier n'est importé que complet et stable.
/// Écarte les fichiers iCloud pas encore téléchargés (`.nom.m4a.icloud`) et ceux dont la taille ou la date
/// change encore (copie ou synchronisation en cours).
public struct SurveillanceDossier: Sendable {
    public struct EtatFichier: Equatable, Sendable {
        public let taille: Int64
        public let modification: Date
        public init(taille: Int64, modification: Date) {
            self.taille = taille
            self.modification = modification
        }
    }

    public let delaiStable: TimeInterval
    private var vus: [String: (etat: EtatFichier, depuis: Date)] = [:]
    private var rendus: Set<String> = []

    public init(delaiStable: TimeInterval = 10) { self.delaiStable = delaiStable }

    public static func estEnAttenteICloud(_ nom: String) -> Bool { nom.hasPrefix(".") && nom.hasSuffix(".icloud") }

    /// Rend les fichiers prêts à importer (chacun une seule fois).
    public mutating func examiner(_ listing: [String: EtatFichier], maintenant: Date) -> [String] {
        vus = vus.filter { listing[$0.key] != nil }
        rendus = rendus.filter { listing[$0] != nil }
        var prets: [String] = []
        for (nom, etat) in listing.sorted(by: { $0.key < $1.key }) {
            guard !nom.hasPrefix("."), ImportAudio.estAudio(URL(fileURLWithPath: nom)), !rendus.contains(nom) else { continue }
            if let v = vus[nom], v.etat == etat {
                if etat.taille > 0, maintenant.timeIntervalSince(v.depuis) >= delaiStable {
                    prets.append(nom)
                    rendus.insert(nom)
                }
            } else {
                vus[nom] = (etat, maintenant)
            }
        }
        return prets
    }

    /// Lit un dossier : nom → taille et date de modification.
    public static func lister(_ dossier: URL) -> [String: EtatFichier] {
        let cles: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: dossier, includingPropertiesForKeys: cles)) ?? []
        var r: [String: EtatFichier] = [:]
        for u in urls {
            guard let v = try? u.resourceValues(forKeys: Set(cles)), v.isRegularFile == true else { continue }
            r[u.lastPathComponent] = EtatFichier(taille: Int64(v.fileSize ?? 0), modification: v.contentModificationDate ?? .distantPast)
        }
        return r
    }
}
