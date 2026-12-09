import Foundation
import Testing
@testable import NotesCore

private func dossierTemporaire() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("nr-orga-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

@Suite struct OrganisationTests {
    @Test func ajoutRenommageChemin() throws {
        var o = Organisation.vide
        let c = try o.ajouterClient("  Boulangerie Martin ")
        let p = try o.ajouterProjet("Site web", client: c.id)
        let i = try o.ajouterProjet("Formation IA", client: nil)
        #expect(c.nom == "Boulangerie Martin")
        #expect(o.chemin(p.id) == "Boulangerie Martin › Site web")
        #expect(o.chemin(i.id) == "Interne › Formation IA")
        try o.renommerClient(c.id, en: "Boulangerie Martin & fils")
        #expect(o.chemin(p.id) == "Boulangerie Martin & fils › Site web")
        try o.renommerProjet(p.id, en: "Site vitrine")
        #expect(o.chemin(p.id) == "Boulangerie Martin & fils › Site vitrine")
        #expect(o.chemin(UUID()) == nil)
    }

    @Test func nomsEnDoubleRefuses() throws {
        var o = Organisation.vide
        let c = try o.ajouterClient("Café Lune")
        #expect(throws: ErreurOrganisation.nomDejaPris("cafe lune")) { try o.ajouterClient("cafe lune") }
        #expect(throws: ErreurOrganisation.nomVide) { try o.ajouterClient("   ") }
        _ = try o.ajouterProjet("SEO", client: c.id)
        #expect(throws: ErreurOrganisation.nomDejaPris("seo")) { try o.ajouterProjet("seo", client: c.id) }
        _ = try o.ajouterProjet("SEO", client: nil)          // autre parent : permis
        try o.renommerClient(c.id, en: "CAFÉ LUNE")           // son propre nom : permis
        let autre = try o.ajouterClient("ClientA")
        #expect(throws: ErreurOrganisation.nomDejaPris("Cafe lune")) { try o.renommerClient(autre.id, en: "Cafe lune") }
    }

    @Test func suppressionClientEmporteSesProjets() throws {
        var o = Organisation.vide
        let c = try o.ajouterClient("ClientA")
        let p = try o.ajouterProjet("Mails", client: c.id)
        let i = try o.ajouterProjet("Veille", client: nil)
        o.supprimerClient(c.id)
        #expect(o.clients.isEmpty && o.projet(p.id) == nil && o.projet(i.id) != nil)
        o.supprimerProjet(i.id)
        #expect(o.projets.isEmpty)
    }

    @Test func allerRetourFichier() throws {
        let f = try dossierTemporaire().appendingPathComponent("organisation.json")
        #expect(Organisation.charger(f) == .vide)
        var o = Organisation.vide
        _ = try o.ajouterClient("ClientA")
        try o.enregistrer(f)
        #expect(Organisation.charger(f) == o)
    }

    @Test func organisationAbimeeGardee() throws {
        let f = try dossierTemporaire().appendingPathComponent("organisation.json")
        try Data("{pas du json".utf8).write(to: f)
        #expect(Organisation.charger(f) == .vide)
        #expect(FileManager.default.fileExists(atPath: f.path + ".abime"))
    }

    @Test func arbreRangeEtTrie() throws {
        var o = Organisation.vide
        let z = try o.ajouterClient("Zèbre"), a = try o.ajouterClient("Atelier")
        let pz = try o.ajouterProjet("Logo", client: z.id)
        _ = try o.ajouterProjet("Vide", client: a.id)
        let pi = try o.ajouterProjet("Veille", client: nil)
        let notes = [elementNote(jour: 3, projet: pz.id), elementNote(jour: 2, projet: nil),
                     elementNote(jour: 1, projet: pz.id), elementNote(jour: 0, projet: pi.id)]
        let arbre = ArbreBibliotheque.construire(notes: notes, organisation: o)
        #expect(arbre.clients.map(\.client.nom) == ["Atelier", "Zèbre"])
        #expect(arbre.clients[0].projets.map(\.projet.nom) == ["Vide"] && arbre.clients[0].projets[0].notes.isEmpty)
        #expect(arbre.clients[1].projets[0].notes.map(\.id) == ["j3", "j1"])
        #expect(arbre.aRanger.map(\.id) == ["j2"])
        #expect(arbre.interne.map(\.projet.nom) == ["Veille"] && arbre.interne[0].notes.map(\.id) == ["j0"])
    }

    /// Review Focus 4 : projet supprimé, ses notes reviennent dans « À ranger ».
    @Test func projetDisparuRetombeARanger() {
        let arbre = ArbreBibliotheque.construire(notes: [elementNote(jour: 1, projet: UUID())], organisation: .vide)
        #expect(arbre.aRanger.map(\.id) == ["j1"])
    }
}

private func elementNote(jour: Int, projet: UUID?) -> ElementNote {
    var m = MetaNote(titre: "Note \(jour)", debut: Date(timeIntervalSince1970: Double(jour) * 86_400), duree: 60,
                     etat: .fait, source: .importe, appli: nil, erreur: nil)
    m.projet = projet
    return ElementNote(id: "j\(jour)", url: URL(fileURLWithPath: "/tmp/j\(jour)"), meta: m)
}
