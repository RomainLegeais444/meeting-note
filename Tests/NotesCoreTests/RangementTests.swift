import Foundation
import Testing
@testable import NotesCore

@Suite struct RangementTests {
    @Test func extractionEtNettoyage() {
        let (md, s) = Rangement.extraire("# T\n\n## En bref\n- a\n\n<!--  Rangement:client=ClientA ;projet= Mails  -->\n")
        #expect(s == SuggestionRangement(client: "ClientA", projet: "Mails"))
        #expect(md == "# T\n\n## En bref\n- a")
    }

    @Test func ligneAbsenteOuAbimee() {
        #expect(Rangement.extraire("# T").suggestion == nil)
        #expect(Rangement.extraire("# T").markdown == "# T")
        let (md, s) = Rangement.extraire("# T\n<!-- rangement: client= ; projet=X -->")
        #expect(s == nil && md == "# T")
    }

    @Test func consigneListeLesNoms() throws {
        var o = Organisation.vide
        let c = try o.ajouterClient("Boulangerie Martin")
        _ = try o.ajouterProjet("Site web", client: c.id)
        _ = try o.ajouterProjet("SEO", client: c.id)
        _ = try o.ajouterProjet("Formation IA", client: nil)
        let t = Rangement.consigne(o)
        #expect(t.contains("<!-- rangement: client=NOM ; projet=NOM -->"))
        #expect(t.contains("- Boulangerie Martin : SEO, Site web") && t.contains("- Interne : Formation IA"))
        #expect(Rangement.consigne(.vide).contains("Aucun pour l'instant."))
    }

    /// Review Focus 3 : Claude écrit un nom existant autrement, la note va chez le client existant.
    @Test func suggestionRattacheeAuxNomsExistants() throws {
        var o = Organisation.vide
        let c = try o.ajouterClient("Café Lune")
        let p = try o.ajouterProjet("Site web", client: c.id)
        #expect(try o.appliquer(SuggestionRangement(client: "cafe lune", projet: "SITE WEB")) == p.id)
        #expect(o.clients.count == 1 && o.projets.count == 1)
        let i = try o.appliquer(SuggestionRangement(client: "interne", projet: "Veille"))
        #expect(o.projet(i)?.client == nil && o.clients.count == 1)
        let n = try o.appliquer(SuggestionRangement(client: "ClientA", projet: "Mails"))
        #expect(o.chemin(n) == "ClientA › Mails")
    }

    @Test func guillemetsEtModeleRecopieIgnores() {
        #expect(Rangement.extraire("# T\n<!-- rangement: client=« Café Lune » ; projet=\"Site web\" -->").suggestion
                == SuggestionRangement(client: "Café Lune", projet: "Site web"))
        #expect(Rangement.extraire("# T\n<!-- rangement: client=NOM ; projet=NOM -->").suggestion == nil)
        let (md, s) = Rangement.extraire("# T\nFin. <!-- rangement: client=ClientA ; projet=Mails -->")
        #expect(md == "# T\nFin." && s?.client == "ClientA")
    }
}
