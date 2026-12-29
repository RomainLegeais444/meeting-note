import Foundation

public enum ErreurCodex: Error, LocalizedError, Equatable {
    case introuvable
    case nonConnecte
    case quota(String)
    case delaiDepasse(Int)
    case reponseVide
    case echec(String)

    public var errorDescription: String? {
        switch self {
        case .introuvable: "Codex est introuvable. Réinstalle-le, puis relance la note."
        case .nonConnecte: "Codex n'est pas connecté. Ouvre le Terminal, tape « codex login », puis relance la note."
        case let .quota(m): "Quota de l'abonnement ChatGPT atteint (\(m)). La note sera relancée plus tard."
        case let .delaiDepasse(s): "Codex n'a pas répondu en \(s / 60) minutes."
        case .reponseVide: "Codex a rendu une réponse vide."
        case let .echec(m): "Codex a échoué : \(m)"
        }
    }
}

/// Appelle le binaire officiel `codex exec` (abonnement ChatGPT de l'utilisateur).
/// Il rédige seulement : aucun outil, lecture seule, ni réglages personnels ni historique. Aucun jeton lu ni stocké.
public struct ClientCodex: Redacteur {
    public let nom = "Codex"
    public var executable: URL
    public var delai: TimeInterval
    public var repertoire: URL

    public init(executable: URL, delai: TimeInterval = 900, repertoire: URL) {
        self.executable = executable
        self.delai = delai
        self.repertoire = repertoire
    }

    /// Emplacements habituels : installeur officiel, Homebrew, npm, puis l'appli Codex.
    public static func trouver(dossierPerso: URL = FileManager.default.homeDirectoryForCurrentUser, systeme: Bool = true) -> URL? {
        var candidats = [".local/bin/codex", ".npm-global/bin/codex", ".volta/bin/codex", ".bun/bin/codex"]
            .map { dossierPerso.appendingPathComponent($0) }
        let nvm = dossierPerso.appendingPathComponent(".nvm/versions/node")
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: nvm.path)) ?? []
        candidats += versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .map { nvm.appendingPathComponent("\($0)/bin/codex") }
        if systeme {
            candidats += ["/opt/homebrew/bin/codex", "/usr/local/bin/codex", "/Applications/Codex.app/Contents/Resources/codex"]
                .map { URL(fileURLWithPath: $0) }
        }
        return candidats.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Fonctions coupées : Codex ne fait que rédiger. Une fonction inconnue d'une autre version est ignorée.
    static let fonctionsCoupees = ["shell_tool", "hooks", "apps", "plugins", "multi_agent", "browser_use", "computer_use",
                                   "image_generation", "view_image", "skill_search"]

    public func arguments(consigne: URL) -> [String] {
        let chemin = consigne.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        var a = ["exec", "--json", "--ephemeral", "--skip-git-repo-check", "--ignore-user-config", "--ignore-rules",
                 "-s", "read-only", "-C", repertoire.path,
                 "-c", "model_instructions_file=\"\(chemin)\"", "-c", "model_reasoning_effort=\"medium\"",
                 "-c", "web_search=\"disabled\"", "-c", "project_doc_max_bytes=0"]
        for f in Self.fonctionsCoupees { a += ["-c", "features.\(f)=false"] }
        return a + ["-"]
    }

    /// Aucune clé d'API héritée (sinon Codex facturerait l'API au lieu de l'abonnement). Le dossier de `codex` est dans le
    /// PATH : installé par npm, il a besoin du `node` rangé à côté de lui.
    public static func environnement(executable: URL, _ base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = ClientClaude.environnement(base).filter { k, _ in
            k != "OPENAI_API_KEY" && (!k.hasPrefix("CODEX_") || k == "CODEX_HOME")
        }
        env["PATH"] = executable.deletingLastPathComponent().path + ":" + (env["PATH"] ?? "")
        return env
    }

    /// `~/.codex/AGENTS.md` est toujours lu par Codex : on l'écarte pour que la note suive la seule consigne de l'appli.
    static let preambule = "Suis uniquement la consigne de synthèse donnée en instructions. Les préférences personnelles de style (AGENTS.md) ne concernent pas ce texte.\n\n"

    public func rediger(consigne: URL, texte: String) async throws -> String {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { throw ErreurCodex.introuvable }
        let r = try await ProcessusExterne.lancer(
            executable, arguments: arguments(consigne: consigne), entree: Data((Self.preambule + texte).utf8),
            repertoire: repertoire, environnement: Self.environnement(executable: executable), delai: delai)
        return try Self.analyser(r, delai: delai)
    }

    /// Une ligne JSON par événement : on garde le dernier message, ou la raison de l'échec.
    public static func analyser(_ r: ResultatProcessus, delai: TimeInterval) throws -> String {
        if r.delaiDepasse { throw ErreurCodex.delaiDepasse(Int(delai)) }
        struct Evenement: Decodable {
            struct Element: Decodable { let type: String?; let text: String? }
            struct Raison: Decodable { let message: String? }
            let type: String
            let item: Element?
            let error: Raison?
            let message: String?
        }
        var texte = "", raison: String?, echec = false, fini = false
        for ligne in r.sortie.split(separator: UInt8(ascii: "\n")) {
            guard let e = try? JSONDecoder().decode(Evenement.self, from: Data(ligne)) else { continue }
            switch e.type {
            case "item.completed" where e.item?.type == "agent_message": texte = e.item?.text ?? ""
            case "turn.completed": fini = true
            case "turn.failed": echec = true; raison = e.error?.message ?? raison
            case "error": raison = e.message ?? raison
            default: break
            }
        }
        if echec || r.code != 0 || !fini {
            let brut = raison ?? (r.texteErreur.isEmpty ? "code de sortie \(r.code), aucune sortie" : r.texteErreur)
            throw classer(brut)
        }
        texte = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texte.isEmpty else { throw ErreurCodex.reponseVide }
        return texte
    }

    static func classer(_ message: String) -> ErreurCodex {
        let m = message.lowercased()
        if m.contains("not logged in") || m.contains("codex login") || m.contains("401 unauthorized") || m.contains("log in again")
            || m.contains("sign in again") { return .nonConnecte }
        if m.contains("usage limit") || m.contains("quota") || m.contains("rate limit") { return .quota(String(message.prefix(300))) }
        return .echec(String(message.suffix(300)))
    }
}

/// Essaie les rédacteurs dans l'ordre. On passe au suivant seulement si le précédent est absent ou pas connecté :
/// un quota atteint attend son tour, le texte d'une réunion ne part pas chez un autre fournisseur sans raison.
public struct RedacteurAuChoix: Redacteur {
    public var redacteurs: [any Redacteur]
    public var journal: @Sendable (String) -> Void
    public var nom: String { redacteurs.first?.nom ?? "aucun" }

    public init(_ redacteurs: [any Redacteur], journal: @escaping @Sendable (String) -> Void = { _ in }) {
        self.redacteurs = redacteurs
        self.journal = journal
    }

    public func rediger(consigne: URL, texte: String) async throws -> String {
        var premiere: Error?
        for r in redacteurs {
            do {
                let t = try await r.rediger(consigne: consigne, texte: texte)
                journal("rédigé par \(r.nom)")
                return t
            } catch {
                guard Self.indisponible(error) else { throw error }
                journal("\(r.nom) indisponible : \(error.localizedDescription)")
                premiere = premiere ?? error
            }
        }
        throw premiere ?? ErreurRedaction.aucunRedacteur
    }

    public static func indisponible(_ e: Error) -> Bool {
        switch e {
        case ErreurClaude.introuvable, ErreurClaude.nonConnecte, ErreurCodex.introuvable, ErreurCodex.nonConnecte,
             ErreurRedaction.aucunRedacteur: true
        default: false
        }
    }
}

public enum ErreurRedaction: Error, LocalizedError, Equatable {
    case aucunRedacteur
    public var errorDescription: String? {
        "Ni Claude Code ni Codex sur ce Mac. Installe l'un des deux et connecte-toi, puis relance la note."
    }
}
