import Foundation

/// Rédige un texte à partir d'une consigne (fichier) et d'une entrée : Claude, Codex, ou un faux pour les tests.
public protocol Redacteur: Sendable {
    var nom: String { get }
    func rediger(consigne: URL, texte: String) async throws -> String
}

public enum ErreurClaude: Error, LocalizedError, Equatable {
    case introuvable
    case nonConnecte
    case quota(String)
    case delaiDepasse(Int)
    case reponseVide
    case echec(String)

    public var errorDescription: String? {
        switch self {
        case .introuvable:
            "Claude Code est introuvable (~/.local/bin/claude). Réinstalle-le, puis relance la note."
        case .nonConnecte:
            "Claude Code n'est pas connecté. Ouvre le Terminal, tape « claude », puis « /login », puis relance la note."
        case let .quota(m):
            "Quota de l'abonnement Claude atteint (\(m)). La note sera relancée plus tard."
        case let .delaiDepasse(s):
            "Claude n'a pas répondu en \(s / 60) minutes."
        case .reponseVide:
            "Claude a rendu une réponse vide."
        case let .echec(m):
            "Claude a échoué : \(m)"
        }
    }
}

/// Appelle le binaire officiel `claude` en mode `-p` (abonnement de l'utilisateur, 0 €).
/// Règles : jamais `--bare`, aucun jeton lu ni stocké, seul le champ `result` du JSON est gardé.
public struct ClientClaude: Redacteur {
    public let nom = "Claude"
    public var executable: URL
    public var modele: String
    public var delai: TimeInterval
    public var repertoire: URL?

    public init(executable: URL, modele: String = "sonnet", delai: TimeInterval = 900, repertoire: URL? = nil) {
        self.executable = executable
        self.modele = modele
        self.delai = delai
        self.repertoire = repertoire
    }

    /// Emplacements habituels du binaire (une appli lancée par le Finder n'a pas le PATH du Terminal).
    public static func trouver(dossierPerso: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        let candidats = [
            dossierPerso.appendingPathComponent(".local/bin/claude"),
            dossierPerso.appendingPathComponent(".claude/local/claude"),
            URL(fileURLWithPath: "/opt/homebrew/bin/claude"),
            URL(fileURLWithPath: "/usr/local/bin/claude"),
        ]
        return candidats.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// `--safe-mode` : ni CLAUDE.md, ni hooks, ni MCP de l'utilisateur (essai 6 : coût ÷277), l'abonnement reste actif.
    public func arguments(consigne: URL) -> [String] {
        ["-p", "--safe-mode", "--model", modele, "--tools", "", "--no-session-persistence",
         "--output-format", "json", "--system-prompt-file", consigne.path]
    }

    /// Environnement de l'appel : PATH complet, et aucune clé d'API héritée (sinon `claude` facturerait l'API au lieu de l'abonnement).
    public static func environnement(_ base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base.filter { k, _ in
            !["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDECODE"].contains(k) && !k.hasPrefix("CLAUDE_CODE_")
        }
        let perso = env["HOME"] ?? NSHomeDirectory()
        env["PATH"] = ["\(perso)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", env["PATH"] ?? ""]
            .filter { !$0.isEmpty }.joined(separator: ":")
        return env
    }

    public func rediger(consigne: URL, texte: String) async throws -> String {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { throw ErreurClaude.introuvable }
        let r = try await ProcessusExterne.lancer(
            executable, arguments: arguments(consigne: consigne), entree: Data(texte.utf8),
            repertoire: repertoire, environnement: Self.environnement(), delai: delai)
        return try Self.analyser(r, delai: delai)
    }

    /// Ne lit que `is_error`, `subtype` et `result` ; le reste du JSON (dont l'échéance du jeton) est ignoré.
    public static func analyser(_ r: ResultatProcessus, delai: TimeInterval) throws -> String {
        if r.delaiDepasse { throw ErreurClaude.delaiDepasse(Int(delai)) }
        struct Reponse: Decodable {
            let is_error: Bool?
            let subtype: String?
            let result: String?
        }
        guard let rep = try? JSONDecoder().decode(Reponse.self, from: r.sortie) else {
            let brut = (r.texteErreur.isEmpty ? String(decoding: r.sortie, as: UTF8.self) : r.texteErreur)
            throw classer(brut.isEmpty ? "code de sortie \(r.code), aucune sortie" : String(brut.prefix(300)))
        }
        let texte = (rep.result ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if rep.is_error == true || r.code != 0 {
            throw classer(texte.isEmpty ? (rep.subtype ?? "code de sortie \(r.code)") : String(texte.prefix(300)))
        }
        guard !texte.isEmpty else { throw ErreurClaude.reponseVide }
        return texte
    }

    static func classer(_ message: String) -> ErreurClaude {
        let m = message.lowercased()
        if m.contains("/login") || m.contains("not logged in") || m.contains("invalid api key") || m.contains("authenticat") {
            return .nonConnecte
        }
        if m.contains("limit") || m.contains("quota") { return .quota(message) }
        return .echec(message)
    }
}
