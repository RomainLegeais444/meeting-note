import Foundation
import Testing
@testable import NotesCore

@Suite struct FilTests {
    private let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Ressources/web")
    private let meta = MetaNote(titre: nil, debut: Date(timeIntervalSince1970: 1_765_290_000), duree: 600, etat: .fait, source: .appel, appli: nil, erreur: nil)
    private let fil = "# Site : boutique\n\n## Fil de la réunion\n### Boutique\n- Contexte : ventes stables\n- Décision : On garde Systeme.io | paiements en place\n- Action : Valider le devis | Claire | jeudi"

    @Test func nouveauFormatPrendLeFil() throws {
        let html = try RenduNote.html(meta: meta, markdown: fil, dossierWeb: web)
        #expect(html.contains("<body class=\"fil\">"))
        #expect(!html.contains("@font-face")) // style Mac natif : police du système
        #expect(html.contains("<h1>Site\u{00A0}: boutique</h1>"))
        #expect(!html.contains("src=\"http"))
    }

    /// Une note rédigée avant le fil garde sa mise en page, même si sa page est refaite (renommage).
    @Test func ancienFormatInchange() throws {
        let html = try RenduNote.html(meta: meta, markdown: "# T\n\n## En bref\nx\n\n## Décisions\ny", dossierWeb: web)
        #expect(html.contains("<body>"))
        #expect(!html.contains("body.fil"))
        #expect(!html.contains("@font-face"))
    }

    /// Les notes existantes ne sont pas refaites au lancement : la version du rendu ne change pas.
    @Test func versionDuRenduInchangee() { #expect(RenduNote.version == 4) }

    @Test func consigneDemandeLeFil() throws {
        let c = try String(contentsOf: web.deletingLastPathComponent().appendingPathComponent("modele-synthese.md"), encoding: .utf8)
        #expect(RenduNote.contientFil(c))
        for e in ["Contexte", "Décision", "Action", "Question"] { #expect(c.contains("- \(e) : ")) }
    }

    @Test func texteBrutSansSeparateur() {
        let t = RenduNote.texte(markdown: fil)
        #expect(t.contains("Action : Valider le devis · Claire · jeudi"))
        #expect(!t.contains("|"))
    }
}
