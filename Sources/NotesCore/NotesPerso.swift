import Foundation

/// Notes tapées par Romain dans le panneau pendant l'enregistrement : `notes.txt` dans le dossier de la note.
/// Elles guident la synthèse, et l'appli les recopie telles quelles dans le rapport (jamais confiées à Claude pour ça).
public enum NotesPerso {
    public static let fichier = "notes.txt"
    public static let titre = "Mes notes"

    public static func lire(_ dossier: URL) -> String {
        ((try? String(contentsOf: dossier.appendingPathComponent(fichier), encoding: .utf8)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Écrit à chaque frappe : une coupure ne perd rien. Champ vidé : le fichier est retiré.
    public static func ecrire(_ texte: String, dans dossier: URL) throws {
        let f = dossier.appendingPathComponent(fichier)
        if texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if FileManager.default.fileExists(atPath: f.path) { try FileManager.default.removeItem(at: f) }
        } else {
            try texte.write(to: f, atomically: true, encoding: .utf8)
        }
    }

    /// Ajouté à l'entrée de l'appel final (jamais au fichier de consigne, que Romain peut modifier). Vide sans notes.
    public static func consigne(_ notes: String) -> String {
        guard !notes.isEmpty else { return "" }
        return """


        Notes prises à la main par « Moi » pendant la réunion :
        <notes>
        \(notes)
        </notes>
        Elles montrent ce qui compte pour lui : développe ces points dans la synthèse quand la réunion en parle, et reprends leur orthographe des noms. Ne présente pas comme dit en réunion ce qui n'est que dans ces notes. N'ajoute pas de section « \(titre) » : l'appli les recopie elle-même.
        """
    }

    /// Section « Mes notes » placée après « En bref » (avant la deuxième section), une ligne par note.
    public static func inserer(_ notes: String, dans markdown: String) -> String {
        let lignes = notes.components(separatedBy: .newlines).map(nettoyer).filter { !$0.isEmpty }
        guard !lignes.isEmpty else { return markdown }
        let section = ["## \(titre)"] + lignes.map { "- \($0)" } + [""]
        var corps = markdown.components(separatedBy: "\n")
        var dansBloc = false
        var sections: [Int] = []
        for (i, l) in corps.enumerated() {
            if l.hasPrefix("```") { dansBloc.toggle() } else if !dansBloc && l.hasPrefix("## ") { sections.append(i) }
        }
        if sections.count > 1 {
            corps.insert(contentsOf: section, at: sections[1])
        } else {
            corps += [""] + section
        }
        return corps.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    /// Une puce tapée à la main n'est pas doublée ; un titre ou un bloc de code ne casse pas la mise en page.
    private static func nettoyer(_ ligne: String) -> String {
        ligne.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"^([-*•+]\s*|[#>]+\s*)+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "```", with: "'''")
    }
}
