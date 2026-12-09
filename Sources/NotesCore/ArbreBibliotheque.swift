import Foundation

/// La barre latérale de la bibliothèque : « À ranger », puis les clients et leurs projets, puis « Interne ».
public struct ArbreBibliotheque: Equatable, Sendable {
    public struct BrancheProjet: Equatable, Sendable {
        public let projet: Projet
        public let notes: [ElementNote]
    }

    public struct BrancheClient: Equatable, Sendable {
        public let client: Client
        public let projets: [BrancheProjet]
    }

    public let aRanger: [ElementNote]
    public let clients: [BrancheClient]
    public let interne: [BrancheProjet]

    /// Clients et projets par nom (ordre français), notes dans l'ordre reçu (le plus récent d'abord, voir `Catalogue.lister`),
    /// projets vides gardés. Une note dont le projet n'existe plus retombe dans « À ranger ».
    public static func construire(notes: [ElementNote], organisation o: Organisation) -> ArbreBibliotheque {
        let tri: (String, String) -> Bool = { $0.localizedStandardCompare($1) == .orderedAscending }
        let connus = Set(o.projets.map(\.id))
        let parProjet = Dictionary(grouping: notes.filter { $0.meta.projet.map(connus.contains) == true }) { $0.meta.projet! }
        func branches(_ client: UUID?) -> [BrancheProjet] {
            o.projets.filter { $0.client == client }.sorted { tri($0.nom, $1.nom) }
                .map { BrancheProjet(projet: $0, notes: parProjet[$0.id] ?? []) }
        }
        return ArbreBibliotheque(
            aRanger: notes.filter { $0.meta.projet.map(connus.contains) != true },
            clients: o.clients.sorted { tri($0.nom, $1.nom) }.map { BrancheClient(client: $0, projets: branches($0.id)) },
            interne: branches(nil))
    }
}
