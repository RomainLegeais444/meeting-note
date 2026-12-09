import Foundation

public enum EtatNote: String, Codable, Sendable {
    case enregistrement, aTraiter, transcription, synthese, fait, echec
}

public enum SourceNote: String, Codable, Sendable {
    case enregistrement, appel, importe
}

/// Contenu de `meta.json`, une note = un dossier.
public struct MetaNote: Codable, Equatable, Sendable {
    public var titre: String?
    public var debut: Date
    public var duree: TimeInterval
    public var etat: EtatNote
    public var source: SourceNote
    public var appli: String?
    public var erreur: String?
    /// Projet où la note est rangée (identifiant de `organisation.json`) ; absent : « À ranger ».
    public var projet: UUID? = nil
    /// Vrai quand Romain a renommé la note : Claude ne remplace plus le titre.
    public var titreManuel: Bool? = nil
    /// Client et projet proposés par Claude, effacés une fois la note rangée.
    public var suggestion: SuggestionRangement? = nil
}

/// Rangement proposé par Claude à la fin de la synthèse (noms, pas identifiants).
public struct SuggestionRangement: Codable, Equatable, Sendable {
    public var client: String
    public var projet: String

    public init(client: String, projet: String) {
        self.client = client
        self.projet = projet
    }
}

public struct DossierNote: Sendable {
    public static let pisteMicro = "micro.caf"
    public static let pisteSysteme = "systeme.caf"
    public static let audio = "audio.m4a"
    public static let transcriptionJSON = "transcription.json"
    public static let transcriptionTexte = "transcription.txt"
    public static let synthese = "synthese.md"
    public static let pageHTML = "note.html"

    public let url: URL
    public let meta: MetaNote

    public var urlMeta: URL { url.appendingPathComponent("meta.json") }

    /// Racine des notes : ~/Library/Application Support/NotesReunion/notes
    public static var racineParDefaut: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotesReunion/notes", isDirectory: true)
    }

    public static func identifiant(pour date: Date, fuseau: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = fuseau
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        return f.string(from: date)
    }

    public static func creer(dans racine: URL, debut: Date, source: SourceNote, appli: String? = nil) throws -> DossierNote {
        let fm = FileManager.default
        try fm.createDirectory(at: racine, withIntermediateDirectories: true)
        let base = identifiant(pour: debut)
        var url = racine.appendingPathComponent(base, isDirectory: true)
        var n = 2
        while fm.fileExists(atPath: url.path) {
            url = racine.appendingPathComponent("\(base)-\(n)", isDirectory: true)
            n += 1
        }
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        let meta = MetaNote(titre: nil, debut: debut, duree: 0, etat: .enregistrement, source: source, appli: appli, erreur: nil)
        let d = DossierNote(url: url, meta: meta)
        try d.enregistrer(meta)
        return d
    }

    public static func ouvrir(_ url: URL) throws -> DossierNote {
        let data = try Data(contentsOf: url.appendingPathComponent("meta.json"))
        return DossierNote(url: url, meta: try decodeur.decode(MetaNote.self, from: data))
    }

    @discardableResult
    public func enregistrer(_ meta: MetaNote) throws -> DossierNote {
        try Self.encodeur.encode(meta).write(to: urlMeta, options: .atomic)
        return DossierNote(url: url, meta: meta)
    }

    /// Relit `meta.json` sur le disque, applique le changement, écrit : une écriture ne perd jamais celle d'un autre
    /// (chaîne de traitement et bibliothèque modifient chacune leurs propres champs).
    @discardableResult
    public func modifier(_ changement: (inout MetaNote) -> Void) throws -> DossierNote {
        Self.verrou.lock()
        defer { Self.verrou.unlock() }
        var m = (try? Self.ouvrir(url).meta) ?? meta
        changement(&m)
        return try enregistrer(m)
    }

    /// Lecture-modification-écriture de `meta.json` d'un seul tenant, entre la chaîne (tâche de fond) et la bibliothèque.
    private static let verrou = NSLock()

    static let encodeur: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    static let decodeur: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
