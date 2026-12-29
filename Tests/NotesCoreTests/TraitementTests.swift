import Foundation
import Testing
@testable import NotesCore

private func dossierTemporaire() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("nr-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private let racineProjet = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

// MARK: transcription

@Suite struct TranscriptionTests {
    @Test func lectureSortieWhisper() throws {
        let json = """
        {"transcription":[
          {"timestamps":{"from":"00:00:00,070","to":"00:00:04,030"},"offsets":{"from":70,"to":4030},"text":" Bonjour à tous."},
          {"timestamps":{"from":"00:00:05,000","to":"00:00:06,000"},"offsets":{"from":5000,"to":6000},"text":" Sous-titres réalisés par la communauté d'Amara.org"},
          {"timestamps":{"from":"00:00:07,000","to":"00:00:09,500"},"offsets":{"from":7000,"to":9500},"text":"   "},
          {"timestamps":{"from":"00:00:10,000","to":"00:00:12,500"},"offsets":{"from":10000,"to":12500},"text":" Budget : 4 500 euros."}
        ]}
        """
        let s = try SortieWhisper.lire(Data(json.utf8))
        #expect(s == [Segment(debut: 0.07, fin: 4.03, texte: "Bonjour à tous."), Segment(debut: 10, fin: 12.5, texte: "Budget : 4 500 euros.")])
    }

    @Test func fusionDansLOrdreDuTempsAvecLocuteurs() {
        let micro = [Segment(debut: 0, fin: 3, texte: "Bonjour, on commence ?"), Segment(debut: 10, fin: 12, texte: "D'accord pour vendredi.")]
        let systeme = [Segment(debut: 4, fin: 9, texte: "Oui, premier point le budget.")]
        let f = Transcription.fusionner(micro: micro, systeme: systeme)
        #expect(f.map(\.locuteur) == [.moi, .autres, .moi])
        #expect(Transcription.texte(f).hasPrefix("[00:00:00] Moi : Bonjour"))
        #expect(Transcription.texte(f).contains("[00:00:04] Interlocuteur : Oui"))
    }

    /// Sans casque, le micro reprend la voix de l'interlocuteur : ce doublon disparaît, ta vraie parole reste.
    @Test func echoDuHautParleurRetire() {
        let micro = [
            Segment(debut: 4.2, fin: 9.1, texte: "oui premier point, le budget"),
            Segment(debut: 9.5, fin: 11, texte: "Parfait, je note."),
        ]
        let systeme = [Segment(debut: 4, fin: 9, texte: "Oui, premier point le budget.")]
        let f = Transcription.fusionner(micro: micro, systeme: systeme)
        #expect(f.count == 2)
        #expect(f[0].locuteur == .autres)
        #expect(f[1].texte == "Parfait, je note.")
    }
}

// MARK: découpage (Review Focus 3)

@Suite struct DecoupageTests {
    /// 2 h de réunion, environ 24 000 mots : plusieurs morceaux de 12 000 mots au plus, coupés entre deux passages, rien de perdu.
    @Test func testDeuxHeures() {
        var segments: [Segment] = []
        var t = 0.0
        var i = 0
        while t < 7200 {
            let mots = 16 + (i * 7) % 31
            segments.append(Segment(debut: t, fin: t + 9, texte: Array(repeating: "mot\(i)", count: mots).joined(separator: " ")))
            t += 9.5
            i += 1
        }
        let total = segments.reduce(0) { $0 + $1.mots }
        #expect(total > 20_000)
        let m = Decoupage.morceaux(segments)
        #expect(m.count >= 2)
        #expect(m.allSatisfy { $0.reduce(0) { $0 + $1.mots } <= 12_000 })
        #expect(m.flatMap { $0 } == segments)
    }

    @Test func courteReunionUnSeulMorceau() {
        let s = [Segment(debut: 0, fin: 1, texte: "un deux trois")]
        #expect(Decoupage.morceaux(s) == [s])
        #expect(Decoupage.morceaux([]).isEmpty)
    }

    @Test func passageGeantSeul() {
        let geant = Segment(debut: 0, fin: 1, texte: Array(repeating: "a", count: 50).joined(separator: " "))
        let m = Decoupage.morceaux([Segment(debut: 0, fin: 1, texte: "b"), geant, Segment(debut: 2, fin: 3, texte: "c")], maxMots: 10)
        #expect(m.count == 3)
    }
}

// MARK: client Claude (Review Focus 2), sur un faux binaire `claude`

@Suite struct ClientClaudeTests {
    /// Faux `claude` : enregistre ses arguments, lit l'entrée standard, se comporte selon `comportement`.
    private func fauxClaude(_ comportement: String) throws -> (ClientClaude, URL) {
        let d = try dossierTemporaire()
        let script = d.appendingPathComponent("claude")
        try """
        #!/bin/zsh
        printf '%s\\n' "$@" > "\(d.path)/arguments.txt"
        cat > "\(d.path)/entree.txt"
        env > "\(d.path)/env.txt"
        \(comportement)
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return (ClientClaude(executable: script, delai: 2, repertoire: d), d)
    }

    @Test func succesNeGardeQueResult() async throws {
        let (c, d) = try fauxClaude(##"print -r -- '{"type":"result","subtype":"success","is_error":false,"result":"# Point hebdo\n\nRésumé","credential_expires_at":123}'"##)
        let consigne = d.appendingPathComponent("consigne.md")
        let r = try await c.rediger(consigne: consigne, texte: "Bonjour à tous")
        #expect(r == "# Point hebdo\n\nRésumé")
        let args = try String(contentsOf: d.appendingPathComponent("arguments.txt"), encoding: .utf8).components(separatedBy: "\n").dropLast()
        #expect(Array(args) == ["-p", "--safe-mode", "--model", "sonnet", "--tools", "", "--no-session-persistence",
                                "--output-format", "json", "--system-prompt-file", consigne.path])
        #expect(!args.contains("--bare"))
        #expect(try String(contentsOf: d.appendingPathComponent("entree.txt"), encoding: .utf8) == "Bonjour à tous")
    }

    @Test func aucuneCleAPIHeritee() {
        let env = ClientClaude.environnement(["HOME": "/Users/x", "ANTHROPIC_API_KEY": "sk-test", "CLAUDE_CODE_ENTRYPOINT": "cli", "PATH": "/usr/bin"])
        #expect(env["ANTHROPIC_API_KEY"] == nil)
        #expect(env["CLAUDE_CODE_ENTRYPOINT"] == nil)
        #expect(env["PATH"]!.hasPrefix("/Users/x/.local/bin:"))
    }

    @Test func isErrorNonConnecte() async throws {
        let (c, d) = try fauxClaude(#"echo '{"type":"result","is_error":true,"result":"Not logged in · Please run /login"}'; exit 1"#)
        await #expect(throws: ErreurClaude.nonConnecte) { try await c.rediger(consigne: d, texte: "x") }
    }

    @Test func quotaAtteint() async throws {
        let (c, d) = try fauxClaude(#"echo '{"type":"result","is_error":true,"result":"Claude AI usage limit reached|1765000000"}'"#)
        await #expect(throws: ErreurClaude.quota("Claude AI usage limit reached|1765000000")) { try await c.rediger(consigne: d, texte: "x") }
    }

    @Test func sortieVide() async throws {
        let (c, d) = try fauxClaude(#"echo '{"type":"result","is_error":false,"result":"   "}'"#)
        await #expect(throws: ErreurClaude.reponseVide) { try await c.rediger(consigne: d, texte: "x") }
    }

    @Test func sortieIllisible() async throws {
        let (c, d) = try fauxClaude("echo 'panne réseau' >&2; exit 3")
        await #expect(throws: ErreurClaude.echec("panne réseau")) { try await c.rediger(consigne: d, texte: "x") }
    }

    @Test func delaiDepasse() async throws {
        let (c, d) = try fauxClaude("sleep 30")
        let debut = Date()
        await #expect(throws: ErreurClaude.delaiDepasse(2)) { try await c.rediger(consigne: d, texte: "x") }
        #expect(Date().timeIntervalSince(debut) < 8)
    }

    @Test func binaireAbsent() async throws {
        let c = ClientClaude(executable: URL(fileURLWithPath: "/nulle/part/claude"))
        await #expect(throws: ErreurClaude.introuvable) { try await c.rediger(consigne: URL(fileURLWithPath: "/tmp"), texte: "x") }
    }
}

// MARK: file de traitement

@Suite struct FileTraitementTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func ordreEtSansDoublon() {
        var f = FileTraitement()
        let a = f.ajouter("a", maintenant: t0), b = f.ajouter("b", maintenant: t0), doublon = f.ajouter("a", maintenant: t0)
        #expect(a && b && !doublon)
        #expect(f.prochaine(maintenant: t0) == "a")
        f.commencer("a", etape: .transcription)
        #expect(f.occupee)
        #expect(f.prochaine(maintenant: t0) == "b")
        f.reussir("a")
        #expect(f.entree("a") == nil)
    }

    @Test func troisReprisesPuisEchec() {
        var f = FileTraitement()
        f.ajouter("a", maintenant: t0)
        var t = t0
        for (i, delai) in FileTraitement.delais.enumerated() {
            f.commencer("a", etape: .synthese)
            let e = f.echouer("a", raison: "quota", reessayable: true, maintenant: t)
            #expect(e == .attente)
            #expect(f.entree("a")?.essais == i + 1)
            #expect(f.prochaine(maintenant: t.addingTimeInterval(delai - 1)) == nil)
            #expect(f.prochaineEcheance() == t.addingTimeInterval(delai))
            t = t.addingTimeInterval(delai)
            #expect(f.prochaine(maintenant: t) == "a")
        }
        #expect(FileTraitement.delais == [30, 120, 600])
        let fin = f.echouer("a", raison: "quota", reessayable: true, maintenant: t)
        #expect(fin == .echec)
        #expect(f.prochaine(maintenant: t.addingTimeInterval(86400)) == nil)
        f.relancer("a", maintenant: t)
        #expect(f.prochaine(maintenant: t) == "a")
        #expect(f.entree("a")?.essais == 0)
    }

    @Test func echecSansRepriseImmediat() {
        var f = FileTraitement()
        f.ajouter("a", maintenant: t0)
        let e = f.echouer("a", raison: "aucune parole", reessayable: false, maintenant: t0)
        #expect(e == .echec)
        #expect(f.entree("a")?.raison == "aucune parole")
    }

    @Test func repriseApresPlantageEtDisque() throws {
        var f = FileTraitement()
        f.ajouter("a", maintenant: t0)
        f.commencer("a", etape: .transcription)
        let url = try dossierTemporaire().appendingPathComponent("file.json")
        try f.enregistrer(url)
        var relue = FileTraitement.charger(url)
        #expect(relue == f)
        relue.reprendreApresLancement()
        #expect(relue.prochaine(maintenant: t0) == "a")
        try Data("pas du json".utf8).write(to: url)
        #expect(FileTraitement.charger(url).entrees.isEmpty)
    }
}

// MARK: chaîne complète avec faux moteurs

struct FauxTranscripteur: Transcripteur {
    let nom: String
    let resultat: @Sendable (URL) throws -> [Segment]
    func transcrire(_ audio: URL) async throws -> [Segment] { try resultat(audio) }
}

final class FauxRedacteur: Redacteur, @unchecked Sendable {
    let nom = "faux"
    var reponses: [Result<String, Error>]
    var entrees: [(URL, String)] = []
    var avant: (() -> Void)?
    init(_ r: [Result<String, Error>]) { reponses = r }
    func rediger(consigne: URL, texte: String) async throws -> String {
        avant?()
        entrees.append((consigne, texte))
        return try reponses.removeFirst().get()
    }
}

@Suite struct SyntheseTests {
    private func note() throws -> DossierNote {
        let racine = try dossierTemporaire()
        let n = try DossierNote.creer(dans: racine, debut: Date(timeIntervalSince1970: 1_765_290_000), source: .appel, appli: "Téléphone")
        try Data([0]).write(to: n.url.appendingPathComponent(DossierNote.pisteMicro))
        try Data([0]).write(to: n.url.appendingPathComponent(DossierNote.pisteSysteme))
        var m = n.meta
        m.etat = .aTraiter
        m.duree = 600
        return try n.enregistrer(m)
    }

    private func config(_ r: FauxRedacteur, transcripteurs: [any Transcripteur]? = nil, maxMots: Int = 12_000) -> ConfigTraitement {
        let parDefaut: [any Transcripteur] = [FauxTranscripteur(nom: "faux") { url in
            url.lastPathComponent == DossierNote.pisteMicro
                ? [Segment(debut: 0, fin: 2, texte: "On valide le budget de 4 500 euros ?")]
                : [Segment(debut: 3, fin: 5, texte: "Oui, validé, envoi vendredi midi.")]
        }]
        return ConfigTraitement(transcripteurs: transcripteurs ?? parDefaut, redacteur: r,
                                consigne: URL(fileURLWithPath: "/c/modele-synthese.md"), consigneMorceau: URL(fileURLWithPath: "/c/modele-morceau.md"),
                                dossierWeb: racineProjet.appendingPathComponent("Ressources/web"), maxMots: maxMots)
    }

    @Test func boutEnBout() async throws {
        let r = FauxRedacteur([.success("# Budget validé\n\n## En bref\nLe budget est validé.\n\n```mermaid\ngraph LR\nA-->B\n```")])
        let n = try await ChaineTraitement.traiter(try note(), config: config(r))
        #expect(n.meta.etat == .fait)
        #expect(n.meta.titre == "Budget validé")
        #expect(r.entrees.count == 1)
        #expect(r.entrees[0].1.contains("[00:00:00] Moi : On valide le budget"))
        #expect(r.entrees[0].1.contains("[00:00:03] Interlocuteur : Oui, validé"))
        #expect(r.entrees[0].1.contains("source : appel (Téléphone)"))
        let html = try String(contentsOf: n.url.appendingPathComponent(DossierNote.pageHTML), encoding: .utf8)
        #expect(html.contains("<h1>Budget validé</h1>"))
        #expect(html.contains("mermaid"))
        #expect(!html.contains("new Chart(toile") || html.contains("window.Chart"))
        #expect(FileManager.default.fileExists(atPath: n.url.appendingPathComponent(DossierNote.transcriptionTexte).path))
        #expect(!html.contains("On valide le budget")) // la note est une synthèse, jamais la transcription
    }

    /// Review Focus 2 : Claude en panne, la transcription reste sur disque et le nouvel essai ne la refait pas.
    @Test func testEchecClaudeGardeTranscription() async throws {
        let n = try note()
        let r = FauxRedacteur([.failure(ErreurClaude.quota("limit")), .success("# Titre\n\nOk")])
        let compteur = Compteur()
        let cfg = config(r, transcripteurs: [FauxTranscripteur(nom: "faux") { _ in compteur.plus(); return [Segment(debut: 0, fin: 1, texte: "bonjour")] }])
        await #expect(throws: ErreurClaude.quota("limit")) { try await ChaineTraitement.traiter(n, config: cfg) }
        let t = n.url.appendingPathComponent(DossierNote.transcriptionTexte)
        #expect(try String(contentsOf: t, encoding: .utf8).contains("bonjour"))
        #expect(try DossierNote.ouvrir(n.url).meta.etat == .synthese)
        #expect(ChaineTraitement.estReessayable(ErreurClaude.quota("limit")))
        let fini = try await ChaineTraitement.traiter(try DossierNote.ouvrir(n.url), config: cfg)
        #expect(fini.meta.etat == .fait)
        #expect(compteur.valeur == 2) // deux pistes, une seule fois
    }

    @Test func secoursQuandWhisperEchoue() async throws {
        let r = FauxRedacteur([.success("# T\n\nx")])
        let cfg = config(r, transcripteurs: [
            FauxTranscripteur(nom: "whisper") { _ in throw ErreurTranscription.moteurIntrouvable("whisper-cli") },
            FauxTranscripteur(nom: "apple") { _ in [Segment(debut: 0, fin: 1, texte: "secours")] },
        ])
        let n = try await ChaineTraitement.traiter(try note(), config: cfg)
        let t = try DossierNote.decodeur.decode(Transcription.self, from: Data(contentsOf: n.url.appendingPathComponent(DossierNote.transcriptionJSON)))
        #expect(t.moteur == "apple")
    }

    @Test func silenceToutLeLong() async throws {
        let cfg = config(FauxRedacteur([]), transcripteurs: [FauxTranscripteur(nom: "faux") { _ in [] }])
        await #expect(throws: ErreurTranscription.aucuneParole) { try await ChaineTraitement.traiter(try note(), config: cfg) }
        #expect(!ChaineTraitement.estReessayable(ErreurTranscription.aucuneParole))
    }

    @Test func ancienneFicheLisible() throws {
        let n = try note()
        let brut = #"{"debut":"2026-12-09T15:00:00Z","duree":60,"etat":"fait","source":"importe"}"#
        try Data(brut.utf8).write(to: n.urlMeta)
        let m = try DossierNote.ouvrir(n.url).meta
        #expect(m.projet == nil && m.titreManuel == nil && m.suggestion == nil)
    }

    /// Review Focus 5 : Romain range et renomme la note pendant la synthèse ; la chaîne ne l'écrase pas.
    @Test func rangementPendantTraitementConserve() async throws {
        let n = try note()
        let projet = UUID()
        let r = FauxRedacteur([.success("# Titre de Claude\n\n## En bref\n- a")])
        r.avant = { _ = try? DossierNote.ouvrir(n.url).modifier { $0.projet = projet; $0.titre = "Mon titre"; $0.titreManuel = true } }
        let fini = try await ChaineTraitement.traiter(n, config: config(r))
        #expect(fini.meta.projet == projet)
        #expect(fini.meta.titre == "Mon titre")
        #expect(fini.meta.etat == .fait)
        let page = try String(contentsOf: fini.url.appendingPathComponent(DossierNote.pageHTML), encoding: .utf8)
        #expect(page.contains("<h1>Mon titre</h1>") && !page.contains("Titre de Claude</h1>"))
    }

    @Test func suggestionEnregistreeEtLigneRetiree() async throws {
        let r = FauxRedacteur([.success("# T\n\n## En bref\n- a\n<!-- rangement: client=ClientA ; projet=Mails -->")])
        let fini = try await ChaineTraitement.traiter(try note(), config: config(r))
        #expect(fini.meta.suggestion == SuggestionRangement(client: "ClientA", projet: "Mails"))
        let md = try String(contentsOf: fini.url.appendingPathComponent(DossierNote.synthese), encoding: .utf8)
        #expect(!md.contains("rangement"))
        #expect(r.entrees.last!.1.contains("<!-- rangement: client=NOM ; projet=NOM -->"))
    }

    @Test func noteDejaRangeeSansNouvelleSuggestion() async throws {
        let n = try note().modifier { $0.projet = UUID() }
        let r = FauxRedacteur([.success("# T\n<!-- rangement: client=ClientA ; projet=Mails -->")])
        let fini = try await ChaineTraitement.traiter(n, config: config(r))
        #expect(fini.meta.suggestion == nil)
        #expect(!r.entrees.last!.1.contains("Rangement :"))
    }

    /// Relecture finale : deux écrivains en même temps (chaîne et bibliothèque) ne perdent aucune écriture.
    @Test func ecrituresSimultaneesSansPerte() async throws {
        let n = try note()
        await withTaskGroup(of: Void.self) { g in
            for _ in 0..<200 { g.addTask { _ = try? n.modifier { $0.duree += 1 } } }
        }
        #expect(try DossierNote.ouvrir(n.url).meta.duree == 800)
    }

    @Test func longueReunionParPartiesPuisFusion() async throws {
        let r = FauxRedacteur([.success("notes 1"), .success("notes 2"), .success("# Finale\n\nTout")])
        let cfg = config(r, transcripteurs: [FauxTranscripteur(nom: "faux") { url in
            url.lastPathComponent == DossierNote.pisteMicro ? (0..<4).map { Segment(debut: Double($0) * 10, fin: Double($0) * 10 + 5, texte: "un deux trois") } : []
        }], maxMots: 6)
        let n = try await ChaineTraitement.traiter(try note(), config: cfg)
        #expect(n.meta.titre == "Finale")
        #expect(r.entrees.map(\.0.lastPathComponent) == ["modele-morceau.md", "modele-morceau.md", "modele-synthese.md"])
        #expect(r.entrees[2].1.contains("## Notes de la partie 2 sur 2\n\nnotes 2"))
        #expect(r.entrees.dropLast().allSatisfy { !$0.1.contains("Rangement :") })
        #expect(r.entrees.last!.1.contains("Rangement :"))
    }
}

private final class Compteur: @unchecked Sendable {
    private let v = NSLock()
    private var n = 0
    func plus() { v.lock(); n += 1; v.unlock() }
    var valeur: Int { v.lock(); defer { v.unlock() }; return n }
}

// MARK: rendu

@Suite struct RenduTests {
    @Test func titreSepare() {
        let (t, c) = RenduNote.separerTitre("\n# Point hebdo\n\n## En bref\nx")
        #expect(t == "Point hebdo")
        #expect(c == "## En bref\nx")
        #expect(RenduNote.separerTitre("## Pas de titre").titre == nil)
    }

    @Test func pageAutonomeEtSure() throws {
        let meta = MetaNote(titre: nil, debut: Date(timeIntervalSince1970: 1_765_290_000), duree: 3720, etat: .fait, source: .enregistrement, appli: nil, erreur: nil)
        let html = try RenduNote.html(meta: meta, markdown: "# Titre <script>alert(1)</script>\n\n## En bref\nTexte </script><b>",
                                      dossierWeb: racineProjet.appendingPathComponent("Ressources/web"))
        #expect(html.contains("default-src 'none'"))
        #expect(!html.contains("<script>alert(1)"))
        #expect(html.contains("&lt;script&gt;alert(1)"))
        #expect(html.contains("Présenter ▸"))
        #expect(!html.contains("Transcription"))
        #expect(!html.contains("Texte </script>"))
        #expect(!html.contains("mermaid.initialize({ startOnLoad: false") || html.contains("window.mermaid"))
        #expect(html.contains("1 h 02"))
        #expect(!html.contains("src=\"http"))
        // mermaid et chart.js ne sont intégrés que si la note en a besoin (5,7 Mo épargnés par note).
        #expect(html.utf8.count < 400_000)
    }
}

// MARK: étape 4 : bibliothèque, import, dossier surveillé

@Suite struct BibliothequeTests {
    @Test func rechercheSansAccentsNiCasse() {
        let t = Catalogue.normaliser("Budget du Premier Trimestre, Écoles et relecture")
        #expect(Catalogue.correspond(texteNormalise: t, requete: "ecoles budget"))
        #expect(Catalogue.correspond(texteNormalise: t, requete: "  "))
        #expect(!Catalogue.correspond(texteNormalise: t, requete: "budget alternant"))
    }

    @Test func listePlusRecenteEnPremier() throws {
        let racine = try dossierTemporaire()
        _ = try DossierNote.creer(dans: racine, debut: Date(timeIntervalSince1970: 100), source: .enregistrement)
        _ = try DossierNote.creer(dans: racine, debut: Date(timeIntervalSince1970: 900), source: .appel)
        try FileManager.default.createDirectory(at: racine.appendingPathComponent("pas-une-note"), withIntermediateDirectories: true)
        let l = Catalogue.lister(racine)
        #expect(l.map(\.meta.source) == [.appel, .enregistrement])
    }

    @Test func importDUnAudio() throws {
        let racine = try dossierTemporaire()
        let source = racineProjet.appendingPathComponent("essais/audio/reference-tts.wav")
        guard FileManager.default.fileExists(atPath: source.path) else { return }
        let n = try ImportAudio.importer(source, dans: racine)
        #expect(n.meta.etat == .aTraiter)
        #expect(n.meta.source == .importe)
        #expect(abs(n.meta.duree - 114) < 2)
        #expect(FileManager.default.fileExists(atPath: n.url.appendingPathComponent("audio.wav").path))
        #expect(FileManager.default.fileExists(atPath: source.path)) // copié, pas déplacé
        #expect(throws: (any Error).self) { try ImportAudio.importer(URL(fileURLWithPath: "/etc/hosts"), dans: racine) }
    }
}

@Suite struct DossierSurveilleTests {
    typealias E = SurveillanceDossier.EtatFichier
    let t0 = Date(timeIntervalSince1970: 0)

    /// Review Focus 5 : fichier iCloud pas encore téléchargé, ou en cours de copie : jamais importé tant qu'il bouge.
    @Test func testFichierInstableIgnore() {
        var s = SurveillanceDossier(delaiStable: 10)
        let d = Date(timeIntervalSince1970: 50)
        #expect(s.examiner([".appel.m4a.icloud": E(taille: 200, modification: d), "copie.m4a": E(taille: 100, modification: d)], maintenant: t0).isEmpty)
        // la copie grossit encore : le compteur repart
        #expect(s.examiner(["copie.m4a": E(taille: 5000, modification: d.addingTimeInterval(8))], maintenant: t0.addingTimeInterval(8)).isEmpty)
        #expect(s.examiner(["copie.m4a": E(taille: 5000, modification: d.addingTimeInterval(8))], maintenant: t0.addingTimeInterval(16)).isEmpty)
        #expect(s.examiner(["copie.m4a": E(taille: 5000, modification: d.addingTimeInterval(8))], maintenant: t0.addingTimeInterval(18)) == ["copie.m4a"])
        // rendu une seule fois
        #expect(s.examiner(["copie.m4a": E(taille: 5000, modification: d.addingTimeInterval(8))], maintenant: t0.addingTimeInterval(60)).isEmpty)
    }

    @Test func videEtNonAudioIgnores() {
        var s = SurveillanceDossier(delaiStable: 1)
        let l = ["vide.m4a": E(taille: 0, modification: t0), "notes.txt": E(taille: 10, modification: t0), ".DS_Store": E(taille: 10, modification: t0)]
        _ = s.examiner(l, maintenant: t0)
        #expect(s.examiner(l, maintenant: t0.addingTimeInterval(5)).isEmpty)
        #expect(SurveillanceDossier.estEnAttenteICloud(".appel.m4a.icloud"))
    }
}

@Suite struct MiseAJourRenduTests {
    @Test func ancienneMiseEnPageRefaiteUneFois() throws {
        let racine = try dossierTemporaire()
        var n = try DossierNote.creer(dans: racine, debut: Date(), source: .enregistrement)
        var m = n.meta
        m.etat = .fait
        n = try n.enregistrer(m)
        try "# Titre\n\n## En bref\nx".write(to: n.url.appendingPathComponent(DossierNote.synthese), atomically: true, encoding: .utf8)
        try "<html>ancienne page avec transcription</html>".write(to: n.url.appendingPathComponent(DossierNote.pageHTML), atomically: true, encoding: .utf8)
        let web = racineProjet.appendingPathComponent("Ressources/web")
        #expect(try RenduNote.mettreAJour(n, dossierWeb: web))
        #expect(try !RenduNote.mettreAJour(n, dossierWeb: web))
        #expect(try String(contentsOf: n.url.appendingPathComponent(DossierNote.pageHTML), encoding: .utf8).contains("Présenter"))
    }
}
