import Foundation

/// Proposition de rangement : Claude la donne dans l'appel final de synthèse, sous forme d'une dernière ligne
/// `<!-- rangement: client=… ; projet=… -->` que l'appli retire avant d'écrire la note.
public enum Rangement {
    /// Texte ajouté à la fin de l'entrée de l'appel final (jamais au fichier de consigne, que Romain peut modifier).
    public static func consigne(_ o: Organisation) -> String {
        let tri: (String, String) -> Bool = { $0.localizedStandardCompare($1) == .orderedAscending }
        func projets(_ client: UUID?) -> String {
            let noms = o.projets.filter { $0.client == client }.map(\.nom).sorted(by: tri)
            return noms.isEmpty ? "aucun projet" : noms.joined(separator: ", ")
        }
        var lignes = o.clients.sorted { tri($0.nom, $1.nom) }.map { "- \($0.nom) : \(projets($0.id))" }
        if o.projets.contains(where: { $0.client == nil }) { lignes.append("- \(Organisation.nomInterne) : \(projets(nil))") }
        return """
        Rangement : termine ta réponse par une dernière ligne exactement de cette forme :
        <!-- rangement: client=NOM ; projet=NOM -->
        Reprends un nom de la liste ci-dessous quand la réunion en parle ; sinon propose un nom court (deux à quatre mots). Pour un sujet sans client, écris client=\(Organisation.nomInterne).
        Clients et projets existants :
        \(lignes.isEmpty ? "Aucun pour l'instant." : lignes.joined(separator: "\n"))
        """
    }

    private static let commentaire = try! NSRegularExpression(pattern: #"[ \t]*<!--\s*rangement\b[^\n]*?-->[ \t]*"#, options: [.caseInsensitive])
    private static let champs = try! NSRegularExpression(
        pattern: #"<!--\s*rangement\s*:\s*client\s*=\s*(.*?)\s*;\s*projet\s*=\s*(.*?)\s*-->"#, options: [.caseInsensitive])

    /// Nom sans guillemets ni espaces de bord ; vide si Claude a recopié le modèle (« NOM »).
    static func nom(_ brut: String) -> String {
        let n = brut.trimmingCharacters(in: CharacterSet(charactersIn: "\"'«»“”‘’").union(.whitespaces))
        return Organisation.cle(n) == "nom" ? "" : n
    }

    /// Retire tout commentaire de rangement du Markdown et lit le dernier. Absent ou incomplet : pas de suggestion.
    public static func extraire(_ markdown: String) -> (markdown: String, suggestion: SuggestionRangement?) {
        let tout = NSRange(markdown.startIndex..., in: markdown)
        var suggestion: SuggestionRangement?
        if let m = champs.matches(in: markdown, range: tout).last,
           let c = Range(m.range(at: 1), in: markdown), let p = Range(m.range(at: 2), in: markdown) {
            let client = nom(String(markdown[c])), projet = nom(String(markdown[p]))
            if !client.isEmpty && !projet.isEmpty { suggestion = SuggestionRangement(client: client, projet: projet) }
        }
        let nettoye = commentaire.stringByReplacingMatches(in: markdown, range: tout, withTemplate: "")
        var lignes = nettoye.components(separatedBy: "\n")
        while let d = lignes.last, d.trimmingCharacters(in: .whitespaces).isEmpty { lignes.removeLast() }
        return (lignes.joined(separator: "\n"), suggestion)
    }
}

extension Organisation {
    /// Range selon la proposition : retrouve (casse et accents ignorés) ou crée le client et le projet. Renvoie le projet.
    public mutating func appliquer(_ s: SuggestionRangement) throws -> UUID {
        let client: UUID?
        if Self.cle(s.client) == Self.cle(Self.nomInterne) {
            client = nil
        } else {
            client = try clientNomme(s.client)?.id ?? ajouterClient(s.client).id
        }
        return try projetNomme(s.projet, client: client)?.id ?? ajouterProjet(s.projet, client: client).id
    }
}
