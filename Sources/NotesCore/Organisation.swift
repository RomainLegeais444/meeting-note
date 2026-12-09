import Foundation

/// Un client de Romain. L'identifiant ne change jamais : renommer ne touche aucune note.
public struct Client: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var nom: String
}

/// Un projet, rangé sous un client, ou dans « Interne » quand `client` est nul.
public struct Projet: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var nom: String
    public var client: UUID?
}

public enum ErreurOrganisation: Error, Equatable, LocalizedError {
    case nomVide
    case nomDejaPris(String)

    public var errorDescription: String? {
        switch self {
        case .nomVide: "Donne un nom."
        case .nomDejaPris(let nom): "« \(nom) » existe déjà."
        }
    }
}

/// Contenu de `organisation.json` : la liste des clients et des projets. Les notes ne pointent que vers l'identifiant d'un projet.
public struct Organisation: Codable, Equatable, Sendable {
    public var clients: [Client]
    public var projets: [Projet]

    public static let vide = Organisation(clients: [], projets: [])
    public static let nomInterne = "Interne"

    /// ~/Library/Application Support/NotesReunion/organisation.json, à côté de `notes/` (jamais dedans).
    public static var urlParDefaut: URL {
        DossierNote.racineParDefaut.deletingLastPathComponent().appendingPathComponent("organisation.json")
    }

    /// Fichier absent : organisation vide. Fichier illisible : copie gardée en `.abime`, puis organisation vide.
    public static func charger(_ url: URL = urlParDefaut) -> Organisation {
        guard let data = try? Data(contentsOf: url) else { return .vide }
        if let o = try? JSONDecoder().decode(Organisation.self, from: data) { return o }
        let copie = URL(fileURLWithPath: url.path + ".abime")
        try? FileManager.default.removeItem(at: copie)
        try? FileManager.default.copyItem(at: url, to: copie)
        return .vide
    }

    public func enregistrer(_ url: URL = urlParDefaut) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(self).write(to: url, options: .atomic)
    }

    // MARK: lecture

    public func projet(_ id: UUID?) -> Projet? { id.flatMap { i in projets.first { $0.id == i } } }
    public func client(_ id: UUID?) -> Client? { id.flatMap { i in clients.first { $0.id == i } } }

    public func clientNomme(_ nom: String) -> Client? {
        let n = Self.cle(nom)
        return clients.first { Self.cle($0.nom) == n }
    }

    public func projetNomme(_ nom: String, client: UUID?) -> Projet? {
        let n = Self.cle(nom)
        return projets.first { $0.client == client && Self.cle($0.nom) == n }
    }

    /// « Client › Projet » ou « Interne › Projet » ; `nil` si le projet n'existe pas.
    public func chemin(_ projet: UUID?) -> String? {
        guard let p = self.projet(projet) else { return nil }
        return "\(p.client == nil ? Self.nomInterne : self.client(p.client)?.nom ?? Self.nomInterne) › \(p.nom)"
    }

    // MARK: modifications

    public mutating func ajouterClient(_ nom: String) throws -> Client {
        let n = try Self.nettoyer(nom)
        if clientNomme(n) != nil { throw ErreurOrganisation.nomDejaPris(n) }
        let c = Client(id: UUID(), nom: n)
        clients.append(c)
        return c
    }

    public mutating func ajouterProjet(_ nom: String, client: UUID?) throws -> Projet {
        let n = try Self.nettoyer(nom)
        if projetNomme(n, client: client) != nil { throw ErreurOrganisation.nomDejaPris(n) }
        let p = Projet(id: UUID(), nom: n, client: client)
        projets.append(p)
        return p
    }

    public mutating func renommerClient(_ id: UUID, en nom: String) throws {
        let n = try Self.nettoyer(nom)
        if let autre = clientNomme(n), autre.id != id { throw ErreurOrganisation.nomDejaPris(n) }
        guard let i = clients.firstIndex(where: { $0.id == id }) else { return }
        clients[i].nom = n
    }

    public mutating func renommerProjet(_ id: UUID, en nom: String) throws {
        let n = try Self.nettoyer(nom)
        guard let i = projets.firstIndex(where: { $0.id == id }) else { return }
        if let autre = projetNomme(n, client: projets[i].client), autre.id != id { throw ErreurOrganisation.nomDejaPris(n) }
        projets[i].nom = n
    }

    /// Supprime le client et ses projets. Les notes qui y étaient retombent dans « À ranger ».
    public mutating func supprimerClient(_ id: UUID) {
        clients.removeAll { $0.id == id }
        projets.removeAll { $0.client == id }
    }

    public mutating func supprimerProjet(_ id: UUID) {
        projets.removeAll { $0.id == id }
    }

    // MARK: noms

    static func nettoyer(_ nom: String) throws -> String {
        let n = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { throw ErreurOrganisation.nomVide }
        return n
    }

    /// Clé de comparaison : casse, accents et espaces de bord ignorés.
    static func cle(_ nom: String) -> String {
        Catalogue.normaliser(nom.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
