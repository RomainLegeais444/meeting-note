import Foundation
import Testing
@testable import NotesCore

@Suite struct ExportTexteTests {
    @Test func texteSansBalisesNiBlocsDeCode() {
        let md = """
        # Point client Atelier Lumen

        ## En bref
        - Premier point
        - **Gras** et `code`

        ## Actions
        | Qui | Quoi | Quand |
        |---|---|---|
        | Claire | Envoyer le devis | 5 janvier |

        ```mermaid
        mindmap
          racine
        ```
        """
        let t = RenduNote.texte(markdown: md)
        #expect(t.contains("Point client Atelier Lumen"))
        #expect(t.contains("Premier point"))
        #expect(t.contains("Gras et code"))
        #expect(t.contains("Claire · Envoyer le devis · 5 janvier"))
        #expect(!t.contains("mindmap"))
        #expect(!t.contains("|"))
        #expect(!t.contains("**"))
        #expect(!t.contains("```"))
        #expect(!t.contains("\n\n\n"))
    }
}
