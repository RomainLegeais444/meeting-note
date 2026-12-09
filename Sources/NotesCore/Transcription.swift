import Foundation

public enum Locuteur: String, Codable, Sendable {
    /// Piste micro : la personne qui enregistre.
    case moi
    /// Piste « son de l'ordinateur » : les voix de l'appel ou de la visio.
    case autres
    /// Une seule piste (import, ancien enregistrement) : on ne sait pas qui parle.
    case inconnu

    public var libelle: String? {
        switch self {
        case .moi: "Moi"
        case .autres: "Interlocuteur"
        case .inconnu: nil
        }
    }
}

/// Un passage de parole, horodaté en secondes depuis le début de l'enregistrement.
public struct Segment: Codable, Equatable, Sendable {
    public var debut: Double
    public var fin: Double
    public var texte: String
    public var locuteur: Locuteur

    public init(debut: Double, fin: Double, texte: String, locuteur: Locuteur = .inconnu) {
        self.debut = debut
        self.fin = fin
        self.texte = texte
        self.locuteur = locuteur
    }

    public var mots: Int { texte.split(whereSeparator: \.isWhitespace).count }
}

/// Contenu de `transcription.json`.
public struct Transcription: Codable, Equatable, Sendable {
    public var moteur: String
    public var segments: [Segment]

    public init(moteur: String, segments: [Segment]) {
        self.moteur = moteur
        self.segments = segments
    }

    public var mots: Int { segments.reduce(0) { $0 + $1.mots } }

    /// Texte envoyé à Claude et lisible par un humain : « [00:01:23] Moi : … ».
    public static func texte(_ segments: [Segment]) -> String {
        segments.map { s in
            let l = s.locuteur.libelle.map { " \($0) :" } ?? ""
            return "[\(horodatage(s.debut))]\(l) \(s.texte)"
        }.joined(separator: "\n")
    }

    public var texte: String { Self.texte(segments) }

    public static func horodatage(_ t: Double) -> String {
        let s = max(0, Int(t))
        return String(format: "%02d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }

    /// Réunit la piste micro (toi) et la piste de l'ordinateur (les autres) dans l'ordre du temps.
    /// Sans casque, le micro reprend aussi la voix des autres (écho) : un passage du micro qui
    /// chevauche dans le temps un passage de l'ordinateur au texte proche est retiré.
    public static func fusionner(micro: [Segment], systeme: [Segment]) -> [Segment] {
        let autres = systeme.map { var s = $0; s.locuteur = .autres; return s }
        let moi = micro.map { var s = $0; s.locuteur = .moi; return s }.filter { m in
            !autres.contains { a in chevauchement(m, a) >= 0.5 && similarite(m.texte, a.texte) >= 0.5 }
        }
        return (moi + autres).sorted { ($0.debut, $0.locuteur == .moi ? 0 : 1) < ($1.debut, $1.locuteur == .moi ? 0 : 1) }
    }

    /// Part de la durée de `a` couverte par `b` (0 à 1).
    static func chevauchement(_ a: Segment, _ b: Segment) -> Double {
        let commun = min(a.fin, b.fin) - max(a.debut, b.debut)
        let duree = a.fin - a.debut
        guard commun > 0 else { return 0 }
        return duree > 0 ? min(1, commun / duree) : 1
    }

    /// Mots en commun rapportés au plus petit des deux textes (0 à 1).
    static func similarite(_ a: String, _ b: String) -> Double {
        let ma = Set(motsNormalises(a)), mb = Set(motsNormalises(b))
        guard !ma.isEmpty, !mb.isEmpty else { return 0 }
        return Double(ma.intersection(mb).count) / Double(min(ma.count, mb.count))
    }

    static func motsNormalises(_ t: String) -> [String] {
        t.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
}

/// Un moteur de transcription : un fichier audio en entrée, des passages horodatés en sortie.
public protocol Transcripteur: Sendable {
    var nom: String { get }
    func transcrire(_ audio: URL) async throws -> [Segment]
}

public enum SortieWhisper {
    private struct Fichier: Decodable {
        struct Ligne: Decodable {
            struct Decalages: Decodable { let from: Int; let to: Int }
            let offsets: Decalages
            let text: String
        }
        let transcription: [Ligne]
    }

    /// Phrases que whisper invente sur du bruit ou de la musique (génériques de sous-titres).
    static let inventions = ["amara.org", "sous-titrage", "sous-titres réalisés", "merci d'avoir regardé"]

    /// Lit le fichier `-oj` de whisper-cli.
    public static func lire(_ data: Data) throws -> [Segment] {
        try JSONDecoder().decode(Fichier.self, from: data).transcription.compactMap { l in
            let t = l.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let bas = t.lowercased()
            guard !t.isEmpty, !inventions.contains(where: { bas.contains($0) }) else { return nil }
            return Segment(debut: Double(l.offsets.from) / 1000, fin: Double(l.offsets.to) / 1000, texte: t)
        }
    }
}
