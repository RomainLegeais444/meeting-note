import Foundation
import Testing
@testable import NotesCore

@Suite struct NotesPersoTests {
    private func dossier() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("nr-notes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    @Test func ecritLitEtRetire() throws {
        let d = try dossier()
        #expect(NotesPerso.lire(d) == "")
        try NotesPerso.ecrire("devis jeudi\n", dans: d)
        #expect(NotesPerso.lire(d) == "devis jeudi")
        try NotesPerso.ecrire("  \n", dans: d)
        #expect(!FileManager.default.fileExists(atPath: d.appendingPathComponent(NotesPerso.fichier).path))
    }

    @Test func insereApresEnBref() {
        let md = "# T\n\n## En bref\n- a\n\n## Fil de la réunion\n### M\n- Contexte : x"
        #expect(NotesPerso.inserer("- devis jeudi\n\n# rappeler Hugo", dans: md)
            == "# T\n\n## En bref\n- a\n\n## Mes notes\n- devis jeudi\n- rappeler Hugo\n\n## Fil de la réunion\n### M\n- Contexte : x\n")
        #expect(NotesPerso.inserer("a", dans: "# T\n\ntexte").hasSuffix("## Mes notes\n- a\n"))
    }

    /// Sans notes, rien ne change : ni l'entrée envoyée à Claude, ni la synthèse.
    @Test func sansNotesRienNeChange() {
        #expect(NotesPerso.consigne("") == "")
        #expect(NotesPerso.inserer(" \n", dans: "# T\n") == "# T\n")
    }

    @Test func boutEnBout() async throws {
        let n0 = try DossierNote.creer(dans: try dossier(), debut: Date(timeIntervalSince1970: 1_765_290_000), source: .appel)
        try Data([0]).write(to: n0.url.appendingPathComponent(DossierNote.pisteMicro))
        try NotesPerso.ecrire("valider le devis de Zoé", dans: n0.url)
        let r = FauxRedacteur([.success("# Point\n\n## En bref\n- ok\n\n## Fil de la réunion\n### Devis\n- Contexte : x")])
        let web = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Ressources/web")
        let c = ConfigTraitement(transcripteurs: [FauxTranscripteur(nom: "faux") { _ in [Segment(debut: 0, fin: 1, texte: "bonjour")] }], redacteur: r,
                                 consigne: URL(fileURLWithPath: "/c/a.md"), consigneMorceau: URL(fileURLWithPath: "/c/b.md"), dossierWeb: web)
        let n = try await ChaineTraitement.traiter(n0, config: c)
        #expect(n.meta.etat == .fait)
        #expect(r.entrees[0].1.contains("valider le devis de Zoé"))
        #expect(try String(contentsOf: n.url.appendingPathComponent(DossierNote.synthese), encoding: .utf8).contains("## Mes notes\n- valider le devis de Zoé"))
        #expect(try String(contentsOf: n.url.appendingPathComponent(DossierNote.pageHTML), encoding: .utf8).contains("valider le devis de Zoé"))
    }
}
