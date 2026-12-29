import Foundation
import Testing
@testable import NotesCore

@Suite struct CodexTests {
    private func resultat(_ lignes: [String], code: Int32 = 0, erreur: String = "", depasse: Bool = false) -> ResultatProcessus {
        ResultatProcessus(code: code, sortie: Data(lignes.joined(separator: "\n").utf8), erreur: Data(erreur.utf8), delaiDepasse: depasse)
    }
    private func dossier() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("codex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func gardeLeDernierMessage() throws {
        let r = resultat([#"{"type":"thread.started","thread_id":"x"}"#, "pas du json",
                          #"{"type":"item.completed","item":{"type":"reasoning","text":"je réfléchis"}}"#,
                          #"{"type":"error","message":"Reconnecting... 1/5"}"#,
                          ##"{"type":"item.completed","item":{"type":"agent_message","text":"# Titre\n\nOk"}}"##,
                          #"{"type":"turn.completed","usage":{}}"#])
        #expect(try ClientCodex.analyser(r, delai: 2) == "# Titre\n\nOk")
    }

    @Test func erreursClassees() {
        #expect(throws: ErreurCodex.nonConnecte) { try ClientCodex.analyser(resultat([], code: 1, erreur: "Not logged in. Run `codex login`"), delai: 2) }
        // Réponse réelle de codex 0.169 sans connexion (29/12/2026) ; un « 401 » dans un identifiant ne compte pas.
        #expect(throws: ErreurCodex.nonConnecte) { try ClientCodex.analyser(resultat([#"{"type":"turn.failed","error":{"message":"unexpected status 401 Unauthorized: Missing bearer or basic authentication in header, url: https://api.openai.com/v1/responses, cf-ray: a7, request id: req_42"}}"#], code: 1), delai: 2) }
        #expect(ClientCodex.classer("erreur 500, req_a401b") == .echec("erreur 500, req_a401b"))
        #expect(throws: ErreurCodex.quota("You've hit your usage limit.")) {
            try ClientCodex.analyser(resultat([#"{"type":"turn.failed","error":{"message":"You've hit your usage limit."}}"#], code: 1), delai: 2) }
        #expect(throws: ErreurCodex.echec("panne")) { try ClientCodex.analyser(resultat([], code: 3, erreur: "panne"), delai: 2) }
        #expect(throws: ErreurCodex.reponseVide) { try ClientCodex.analyser(resultat([#"{"type":"turn.completed"}"#]), delai: 2) }
        #expect(throws: ErreurCodex.delaiDepasse(2)) { try ClientCodex.analyser(resultat([], depasse: true), delai: 2) }
    }

    /// Réponse coupée en route : jamais prise pour une note complète.
    @Test func reponseInterrompueRefusee() {
        #expect(throws: ErreurCodex.self) {
            try ClientCodex.analyser(resultat([#"{"type":"item.completed","item":{"type":"agent_message","text":"début"}}"#]), delai: 2) }
    }

    @Test func isoleEtSansOutil() {
        let c = ClientCodex(executable: URL(fileURLWithPath: "/x/codex"), repertoire: URL(fileURLWithPath: "/tmp/vide"))
        let a = c.arguments(consigne: URL(fileURLWithPath: "/a b/con\"signe.md"))
        #expect(a.first == "exec" && a.last == "-")
        #expect(["--ephemeral", "--ignore-user-config", "--ignore-rules", "read-only"].allSatisfy(a.contains))
        #expect(a.contains("features.shell_tool=false") && a.contains("web_search=\"disabled\""))
        #expect(a.contains(#"model_instructions_file="/a b/con\"signe.md""#))
        #expect(!a.contains { $0.contains("danger") })
    }

    @Test func aucuneCleHeritee() {
        let e = ClientCodex.environnement(executable: URL(fileURLWithPath: "/n/bin/codex"),
            ["HOME": "/Users/x", "OPENAI_API_KEY": "sk", "CODEX_API_KEY": "sk", "CODEX_SANDBOX": "s", "CODEX_HOME": "/h", "PATH": "/usr/bin"])
        #expect(e["OPENAI_API_KEY"] == nil && e["CODEX_API_KEY"] == nil && e["CODEX_SANDBOX"] == nil)
        #expect(e["CODEX_HOME"] == "/h" && e["PATH"]!.hasPrefix("/n/bin:"))
    }

    @Test func trouveLaVersionNodeLaPlusRecente() throws {
        let d = try dossier()
        #expect(ClientCodex.trouver(dossierPerso: d, systeme: false) == nil)
        for v in ["v9.1.0", "v22.3.0"] {
            let b = d.appendingPathComponent(".nvm/versions/node/\(v)/bin")
            try FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: b.appendingPathComponent("codex").path, contents: Data(), attributes: [.posixPermissions: 0o755])
        }
        #expect(ClientCodex.trouver(dossierPerso: d, systeme: false)?.path.contains("v22.3.0") == true)
    }

    // MARK: choix du rédacteur

    private let consigne = URL(fileURLWithPath: "/tmp/consigne.md")

    @Test func claudeAbsentOuDeconnecteLaisseLaPlace() async throws {
        for e in [ErreurClaude.introuvable, .nonConnecte] {
            let r = RedacteurAuChoix([FauxRedacteur([.failure(e)]), FauxRedacteur([.success("par codex")])])
            #expect(try await r.rediger(consigne: consigne, texte: "x") == "par codex")
        }
    }

    /// Le texte ne part pas chez un second fournisseur pour un quota ou une panne passagère.
    @Test func quotaNeChangePasDeFournisseur() async {
        let r = RedacteurAuChoix([FauxRedacteur([.failure(ErreurClaude.quota("limit"))]), FauxRedacteur([.success("par codex")])])
        await #expect(throws: ErreurClaude.quota("limit")) { try await r.rediger(consigne: consigne, texte: "x") }
    }

    @Test func aucunRedacteurNeReessaiePas() async {
        await #expect(throws: ErreurRedaction.aucunRedacteur) { try await RedacteurAuChoix([]).rediger(consigne: consigne, texte: "x") }
        #expect(!ChaineTraitement.estReessayable(ErreurRedaction.aucunRedacteur))
        #expect(!ChaineTraitement.estReessayable(ErreurCodex.nonConnecte))
        #expect(ChaineTraitement.estReessayable(ErreurCodex.quota("x")))
    }

    @Test func nomDuCompteDansLEntete() {
        let m = MetaNote(titre: nil, debut: Date(), duree: 60, etat: .aTraiter, source: .appel, appli: nil, erreur: nil)
        #expect(ChaineTraitement.entete(source: "appel", m, nom: "Martin Léa").contains("qui enregistre (nom du compte Mac : Martin Léa) ;"))
        #expect(ChaineTraitement.entete(source: "appel", m, nom: "").contains("qui enregistre ;"))
    }

    // MARK: tirets du fil

    @Test func tiretsRemisSeulementDansLeFil() {
        let m = "# T\n\n## En bref\nAction : libre\n\n## Fil de la réunion\n### Budget\nContexte : a  \n**Décision** : b | c\n- Action : d | e | f\n\n## Suite\nQuestion : g"
        #expect(RenduNote.tiretsDuFil(m) == "# T\n\n## En bref\nAction : libre\n\n## Fil de la réunion\n### Budget\n- Contexte : a\n- **Décision** : b | c\n- Action : d | e | f\n\n## Suite\nQuestion : g")
    }
}
