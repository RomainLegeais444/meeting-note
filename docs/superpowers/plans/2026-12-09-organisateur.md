# Organisateur de réunions : plan d'implémentation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** ranger les notes de la bibliothèque par client et par projet, avec création, renommage, glisser-déposer et une proposition de rangement faite par Claude pendant la synthèse.

**Architecture:** les notes restent des dossiers datés dans `notes/` ; le rangement est une étiquette (`projet`, UUID) dans `meta.json` et un fichier `organisation.json` (clients, projets). La logique pure (organisation, arbre, ligne de rangement, écritures de `meta.json` sans perte) vit dans `NotesCore` et se teste ; les vues SwiftUI de `NotesReunion` ne font qu'appeler ces fonctions.

**Tech Stack:** Swift 6, SwiftUI (macOS), Swift Testing (`@Test`, `#expect`), aucune dépendance nouvelle.

**Spec:** `docs/superpowers/specs/2026-12-09-organisateur-design.md`

## Global Constraints

1. Aucun fichier de note ne change de place sur le disque ; la file de traitement n'est pas modifiée.
2. `organisation.json` : `~/Library/Application Support/NotesReunion/organisation.json`, écriture atomique, à côté de `notes/` (jamais dedans).
3. `modele-synthese.md` n'est jamais modifié par l'appli.
4. Aucun appel Claude en plus : la proposition de rangement passe dans l'appel final de synthèse.
5. Rien n'est rangé sans clic de Romain ; supprimer un client ou un projet ne supprime aucune note.
6. Textes de l'interface en français, tutoiement, ponctuation française (« › » entre client et projet).
7. Les 55 tests existants restent verts ; `swift test` doit passer à chaque commit.

## Review Focus

1. `organisation.json` absent ou abîmé : l'appli démarre avec une organisation vide, garde une copie `organisation.json.abime`, toutes les notes sont « À ranger » (test `organisationAbimeeGardee`, tâche 1).
2. Nom vide, fait d'espaces, ou doublon à la casse et aux accents près (« ClientA » et « clienta », « Café » et « Cafe ») : refusé avec un message clair (test `nomsEnDoubleRefuses`, tâche 1).
3. Claude écrit le nom d'un client existant avec d'autres accents ou majuscules : la note est rattachée au client existant, pas à un doublon (test `suggestionRattacheeAuxNomsExistants`, tâche 3).
4. Projet supprimé alors que des notes y pointent encore : ces notes apparaissent dans « À ranger » (test `projetDisparuRetombeARanger`, tâche 4).
5. Romain range ou renomme une note pendant son traitement : la chaîne n'écrase ni le projet ni le titre (test `rangementPendantTraitementConserve`, tâche 2).

---

### Task 1: Organisation (clients, projets, fichier)

**Files:**
- Create: `Sources/NotesCore/Organisation.swift`
- Test: `Tests/NotesCoreTests/OrganisationTests.swift`

**Interfaces:**
- Produces:
  - `public struct Client: Codable, Equatable, Identifiable, Sendable { public let id: UUID; public var nom: String }`
  - `public struct Projet: Codable, Equatable, Identifiable, Sendable { public let id: UUID; public var nom: String; public var client: UUID? }` (`client == nil` = Interne)
  - `public struct Organisation: Codable, Equatable, Sendable { public var clients: [Client]; public var projets: [Projet] }` avec `static let vide`
  - `public enum ErreurOrganisation: Error, Equatable, LocalizedError { case nomVide, nomDejaPris(String) }` (messages : « Donne un nom. », « « X » existe déjà. »)
  - `static var urlParDefaut: URL`, `static func charger(_ url: URL = urlParDefaut) -> Organisation`, `func enregistrer(_ url: URL = urlParDefaut) throws`
  - `mutating func ajouterClient(_ nom: String) throws -> Client`
  - `mutating func ajouterProjet(_ nom: String, client: UUID?) throws -> Projet`
  - `mutating func renommerClient(_ id: UUID, en nom: String) throws`, `mutating func renommerProjet(_ id: UUID, en nom: String) throws`
  - `mutating func supprimerClient(_ id: UUID)` (supprime aussi ses projets), `mutating func supprimerProjet(_ id: UUID)`
  - `func projet(_ id: UUID?) -> Projet?`, `func client(_ id: UUID?) -> Client?`, `func clientNomme(_ nom: String) -> Client?`, `func projetNomme(_ nom: String, client: UUID?) -> Projet?`
  - `func chemin(_ projet: UUID?) -> String?` → « Client › Projet » ou « Interne › Projet », `nil` si projet inconnu

Noms : espaces de début et de fin retirés ; comparaison par `Catalogue.normaliser` (casse et accents ignorés). Unicité : clients entre eux ; projets d'un même client (ou d'Interne) entre eux. Renommer avec son propre nom (même normalisé) est permis.

- [ ] **Step 1: Write the failing tests**

```swift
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
    }

    @Test func suppressionClientEmporteSesProjets() throws {
        var o = Organisation.vide
        let c = try o.ajouterClient("ClientA")
        let p = try o.ajouterProjet("Mails", client: c.id)
        o.supprimerClient(c.id)
        #expect(o.clients.isEmpty && o.projet(p.id) == nil)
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
}
```

`dossierTemporaire()` est privée dans `TraitementTests.swift` : la recopier en privé dans le nouveau fichier.

- [ ] **Step 2:** `swift test --filter OrganisationTests` → FAIL (types inconnus).
- [ ] **Step 3:** implémenter `Organisation.swift` selon les interfaces. `charger` : fichier absent → `.vide` ; illisible → copie en `.abime` (remplace une copie précédente) puis `.vide`. `enregistrer` : crée le dossier parent, `JSONEncoder` `.prettyPrinted, .sortedKeys`, `.atomic`.
- [ ] **Step 4:** `swift test` → tout PASS (55 + 5).
- [ ] **Step 5:** commit « Organisateur : clients et projets ».

### Task 2: Fiche de note étendue et écritures sans perte

**Files:**
- Modify: `Sources/NotesCore/DossierNote.swift` (MetaNote, nouvelle méthode)
- Modify: `Sources/NotesCore/ChaineTraitement.swift` (`traiter`)
- Modify: `Sources/NotesCore/RenduNote.swift` (`html` : priorité du titre)
- Test: `Tests/NotesCoreTests/TraitementTests.swift` (suite `SyntheseTests`)

**Interfaces:**
- Consumes: rien des autres tâches.
- Produces:
  - `MetaNote` gagne `public var projet: UUID?`, `public var titreManuel: Bool?`, `public var suggestion: SuggestionRangement?` (tous optionnels : les anciens `meta.json` se lisent tels quels ; ajouter des valeurs par défaut `nil` à l'init mémberwise utilisé par `DossierNote.creer`).
  - `public struct SuggestionRangement: Codable, Equatable, Sendable { public var client: String; public var projet: String }`
  - `@discardableResult public func modifier(_ changement: (inout MetaNote) -> Void) throws -> DossierNote` sur `DossierNote` : relit `meta.json` sur le disque, applique le changement, écrit, renvoie la note à jour.

- [ ] **Step 1: Write the failing tests** (dans `SyntheseTests`, en réutilisant `note()` et `config(_:)` existants)

```swift
@Test func ancienneFicheLisible() throws {
    let n = try note()
    let brut = #"{"debut":"2026-12-09T15:00:00Z","duree":60,"etat":"fait","source":"importe"}"#
    try Data(brut.utf8).write(to: n.urlMeta)
    let m = try DossierNote.ouvrir(n.url).meta
    #expect(m.projet == nil && m.titreManuel == nil && m.suggestion == nil)
}

@Test func rangementPendantTraitementConserve() async throws {
    let n = try note()
    let projet = UUID()
    // Le faux rédacteur range et renomme la note « pendant » la synthèse, comme Romain dans la bibliothèque.
    let r = FauxRedacteur([.success("# Titre de Claude\n\n## En bref\n- a")])
    r.avant = { try? DossierNote.ouvrir(n.url).modifier { $0.projet = projet; $0.titre = "Mon titre"; $0.titreManuel = true } }
    let fini = try await ChaineTraitement.traiter(n, config: config(r))
    #expect(fini.meta.projet == projet)
    #expect(fini.meta.titre == "Mon titre")
    let page = try String(contentsOf: fini.url.appendingPathComponent(DossierNote.pageHTML), encoding: .utf8)
    #expect(page.contains("<h1>Mon titre</h1>") && !page.contains("Titre de Claude</h1>"))
}
```

Ajouter à `FauxRedacteur` : `var avant: (() -> Void)?`, appelé au début de `rediger`.

- [ ] **Step 2:** `swift test --filter SyntheseTests` → FAIL.
- [ ] **Step 3:** ajouter les champs et `modifier` ; dans `traiter`, remplacer chaque `n.enregistrer(m)` par `n.modifier { … }` qui ne touche que `etat`, `erreur`, et à la fin `titre` seulement si `titreManuel != true` ; le rendu HTML final lit la fiche relue juste avant. Dans `RenduNote.html`, titre = `meta.titre` si `meta.titreManuel == true`, sinon comportement actuel.
- [ ] **Step 4:** `swift test` → tout PASS.
- [ ] **Step 5:** commit « Organisateur : fiche de note étendue, écritures sans perte ».

### Task 3: Proposition de rangement par Claude

**Files:**
- Create: `Sources/NotesCore/Rangement.swift`
- Modify: `Sources/NotesCore/ChaineTraitement.swift` (`ConfigTraitement`, `traiter`, `synthese`)
- Modify: `Sources/NotesReunion/ServiceTraitement.swift:179` (passer l'organisation)
- Test: `Tests/NotesCoreTests/RangementTests.swift`, `Tests/NotesCoreTests/TraitementTests.swift`

**Interfaces:**
- Consumes: `Organisation`, `ErreurOrganisation` (tâche 1) ; `SuggestionRangement`, `MetaNote.projet`, `DossierNote.modifier` (tâche 2).
- Produces:
  - `public enum Rangement { static func consigne(_ o: Organisation) -> String; static func extraire(_ markdown: String) -> (markdown: String, suggestion: SuggestionRangement?) }`
  - `extension Organisation { public mutating func appliquer(_ s: SuggestionRangement) throws -> UUID }` : retrouve ou crée le client (sauf `Interne`, insensible à la casse et aux accents → client `nil`), retrouve ou crée le projet sous ce client, renvoie l'UUID du projet.
  - `ConfigTraitement` gagne `public var organisation: @Sendable () -> Organisation` (paramètre d'init avec défaut `{ .vide }`).

Consigne (texte ajouté à la fin du `texte` de l'appel final, jamais au fichier de consigne, car `Redacteur.rediger` prend un fichier) :

```
Rangement : termine ta réponse par une dernière ligne exactement de cette forme :
<!-- rangement: client=NOM ; projet=NOM -->
Reprends un nom de la liste ci-dessous quand la réunion en parle ; sinon propose un nom court (deux à quatre mots). Pour un sujet sans client, écris client=Interne.
Clients et projets existants :
- Boulangerie Martin : Site web, SEO
- Interne : Formation IA
```

(liste vide → « Aucun pour l'instant. »)

Analyse de la ligne : expression tolérante aux espaces et à la casse de `rangement`, dernière occurrence ; la ligne est retirée du Markdown renvoyé (et les lignes vides finales) ; nom vide ou ligne mal formée → suggestion `nil`, Markdown nettoyé quand même.

- [ ] **Step 1: Write the failing tests**

```swift
@Suite struct RangementTests {
    @Test func extractionEtNettoyage() {
        let (md, s) = Rangement.extraire("# T\n\n## En bref\n- a\n\n<!--  Rangement:client=ClientA ;projet= Mails  -->\n")
        #expect(s == SuggestionRangement(client: "ClientA", projet: "Mails"))
        #expect(md == "# T\n\n## En bref\n- a")
    }
    @Test func ligneAbsenteOuAbimee() {
        #expect(Rangement.extraire("# T").suggestion == nil)
        let (md, s) = Rangement.extraire("# T\n<!-- rangement: client= ; projet=X -->")
        #expect(s == nil && md == "# T")
    }
    @Test func consigneListeLesNoms() throws {
        var o = Organisation.vide
        let c = try o.ajouterClient("Boulangerie Martin")
        _ = try o.ajouterProjet("Site web", client: c.id)
        _ = try o.ajouterProjet("Formation IA", client: nil)
        let t = Rangement.consigne(o)
        #expect(t.contains("- Boulangerie Martin : Site web") && t.contains("- Interne : Formation IA"))
        #expect(Rangement.consigne(.vide).contains("Aucun pour l'instant."))
    }
    @Test func suggestionRattacheeAuxNomsExistants() throws {
        var o = Organisation.vide
        let c = try o.ajouterClient("Café Lune")
        let p = try o.ajouterProjet("Site web", client: c.id)
        #expect(try o.appliquer(SuggestionRangement(client: "cafe lune", projet: "SITE WEB")) == p.id)
        #expect(o.clients.count == 1 && o.projets.count == 1)
        let i = try o.appliquer(SuggestionRangement(client: "interne", projet: "Veille"))
        #expect(o.projet(i)?.client == nil)
    }
}
```

Dans `SyntheseTests` :

```swift
@Test func suggestionEnregistreeEtLigneRetiree() async throws {
    let r = FauxRedacteur([.success("# T\n\n## En bref\n- a\n<!-- rangement: client=ClientA ; projet=Mails -->")])
    let fini = try await ChaineTraitement.traiter(try note(), config: config(r))
    #expect(fini.meta.suggestion == SuggestionRangement(client: "ClientA", projet: "Mails"))
    let md = try String(contentsOf: fini.url.appendingPathComponent(DossierNote.synthese), encoding: .utf8)
    #expect(!md.contains("rangement") && r.entrees.last!.1.contains("<!-- rangement: client=NOM ; projet=NOM -->"))
}

@Test func noteDejaRangeeSansNouvelleSuggestion() async throws {
    let n = try note().modifier { $0.projet = UUID() }
    let r = FauxRedacteur([.success("# T\n<!-- rangement: client=ClientA ; projet=Mails -->")])
    let fini = try await ChaineTraitement.traiter(n, config: config(r))
    #expect(fini.meta.suggestion == nil && !r.entrees.last!.1.contains("Rangement :"))
}
```

Et dans le test existant de la longue réunion (découpage en parties) : vérifier que seules les entrées finales contiennent « Rangement : » (`r.entrees.dropLast().allSatisfy { !$0.1.contains("Rangement :") }`).

- [ ] **Step 2:** `swift test --filter "RangementTests|SyntheseTests"` → FAIL.
- [ ] **Step 3:** implémenter `Rangement.swift` et `appliquer` ; dans `synthese`, ajouter `"\n\n" + Rangement.consigne(config.organisation())` au texte de l'appel final seulement si `n.meta.projet == nil` (relu par `DossierNote.ouvrir` juste avant) ; dans `traiter`, `Rangement.extraire` avant l'écriture de `synthese.md`, puis `modifier` : `suggestion = projet == nil ? s : nil`. Dans `ServiceTraitement.configuration()`, passer `organisation: { Organisation.charger() }`.
- [ ] **Step 4:** `swift test` → tout PASS.
- [ ] **Step 5:** commit « Organisateur : proposition de rangement par Claude ».

### Task 4: Arbre de la bibliothèque

**Files:**
- Create: `Sources/NotesCore/ArbreBibliotheque.swift`
- Test: `Tests/NotesCoreTests/OrganisationTests.swift`

**Interfaces:**
- Consumes: `Organisation`, `Client`, `Projet` (tâche 1) ; `ElementNote`, `MetaNote.projet` (tâche 2).
- Produces:

```swift
public struct ArbreBibliotheque: Equatable, Sendable {
    public struct BrancheProjet: Equatable, Sendable { public let projet: Projet; public let notes: [ElementNote] }
    public struct BrancheClient: Equatable, Sendable { public let client: Client; public let projets: [BrancheProjet] }
    public let aRanger: [ElementNote]
    public let clients: [BrancheClient]
    public let interne: [BrancheProjet]
    public static func construire(notes: [ElementNote], organisation: Organisation) -> ArbreBibliotheque
}
```

Tri : clients et projets par nom (ordre français, `localizedStandardCompare`) ; notes par date décroissante (ordre déjà donné par `Catalogue.lister`) ; projets vides inclus ; note dont le projet n'existe plus → `aRanger`.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func arbreRangeEtTrie() throws {
    var o = Organisation.vide
    let z = try o.ajouterClient("Zèbre"), a = try o.ajouterClient("Atelier")
    let pz = try o.ajouterProjet("Logo", client: z.id)
    _ = try o.ajouterProjet("Vide", client: a.id)
    let pi = try o.ajouterProjet("Veille", client: nil)
    let notes = [elementNote(jour: 3, projet: pz.id), elementNote(jour: 2, projet: nil), elementNote(jour: 1, projet: pz.id), elementNote(jour: 0, projet: pi.id)]
    let arbre = ArbreBibliotheque.construire(notes: notes, organisation: o)
    #expect(arbre.clients.map(\.client.nom) == ["Atelier", "Zèbre"])
    #expect(arbre.clients[0].projets.map(\.projet.nom) == ["Vide"] && arbre.clients[0].projets[0].notes.isEmpty)
    #expect(arbre.clients[1].projets[0].notes.map(\.id) == ["j3", "j1"])
    #expect(arbre.aRanger.map(\.id) == ["j2"] && arbre.interne[0].notes.map(\.id) == ["j0"])
}

@Test func projetDisparuRetombeARanger() {
    let arbre = ArbreBibliotheque.construire(notes: [elementNote(jour: 1, projet: UUID())], organisation: .vide)
    #expect(arbre.aRanger.map(\.id) == ["j1"])
}
```

Aide privée `elementNote(jour:projet:) -> ElementNote` : `id` « j\(jour) », URL temporaire quelconque, `MetaNote` avec `debut` = jour × 86 400 s, état `.fait`. `ElementNote` a un init mémberwise interne : y accéder par `@testable import`.

- [ ] **Step 2:** `swift test --filter OrganisationTests` → FAIL.
- [ ] **Step 3:** implémenter `construire`.
- [ ] **Step 4:** `swift test` → tout PASS.
- [ ] **Step 5:** commit « Organisateur : arbre de la bibliothèque ».

### Task 5: Bibliothèque rangée (interface)

**Files:**
- Modify: `Sources/NotesReunion/Vues/VueBibliotheque.swift` (modèle, barre latérale, détail)
- Create si le fichier dépasse 500 lignes : `Sources/NotesReunion/Vues/BarreLaterale.swift` (barre latérale et ses menus)

**Interfaces:**
- Consumes: tout ce qui précède : `Organisation.charger/enregistrer`, opérations d'ajout, renommage, suppression, `appliquer`, `chemin` ; `ArbreBibliotheque.construire` ; `DossierNote.modifier` ; `RenduNote.html` ; `ErreurOrganisation.errorDescription` pour les alertes.
- Produces: rien pour d'autres tâches.

Comportement (tout vient de la spec, section « Bibliothèque ») :
1. `ModeleBibliotheque` gagne `@Published var organisation: Organisation`, relue avec les notes à chaque rafraîchissement (2 s), et une sélection de la barre latérale : `enum Rubrique: Hashable { case aRanger, recentes, projet(UUID) }` (« À ranger » sélectionné par défaut s'il contient des notes, sinon « Récentes »). Chaque modification passe par une fonction du modèle qui écrit puis rafraîchit : `ranger(_ note: String, dans projet: UUID?)`, `renommerNote(_ id: String, en titre: String)` (fiche + `note.html` re-rendu depuis `synthese.md` si la note est faite), `accepterSuggestion(_ id: String)`, `ajouterClient`, `ajouterProjet(_:client:)`, `renommerClient/Projet`, `supprimerClient/Projet` (avec le nombre de notes rendues). Erreurs d'organisation : `NSAlert` avec le message français.
2. Barre latérale : sections « À ranger (n) », « Récentes », puis un `DisclosureGroup` par client contenant ses projets, puis « Interne ». L'état replié est retenu dans `@AppStorage("bibliotheque.replies")` (identifiants séparés par des virgules). La liste des notes de la rubrique choisie s'affiche dans une colonne du milieu (`NavigationSplitView` à trois colonnes : rubriques, notes, note), notes par date décroissante, ligne actuelle `LigneNote` réutilisée.
3. Recherche : requête non vide → colonne du milieu = résultats de toutes les rubriques, chaque ligne avec son chemin sous la date (« À ranger » pour les notes non rangées).
4. Créer : bouton + en bas de la barre latérale, menu « Nouveau client », « Nouveau projet » ; le projet va dans le client sélectionné ou le client de la rubrique choisie, sinon Interne. Nom saisi sur place, comme dans le Finder.
5. Renommer : double-clic ou menu contextuel « Renommer » sur un client, un projet ou une note.
6. Ranger : glisser une note (`draggable` de son identifiant) sur un projet ou sur « À ranger » ; menu contextuel « Déplacer vers… » qui liste les projets par client.
7. Supprimer : menu contextuel sur un client ou un projet, confirmation « Supprimer le projet « X » ? Ses 4 notes retourneront dans « À ranger ». Aucune note n'est supprimée. »
8. Détail de la note : dans la barre d'outils, le chemin « Client › Projet » (menu qui permet de changer de projet) ; pour une note avec `suggestion` et sans projet, un bandeau au-dessus de la page : « Ranger dans Boulangerie Martin › Site web ? » [Ranger] [Choisir…].

- [ ] **Step 1:** implémenter le modèle et les vues ci-dessus.
- [ ] **Step 2:** `swift test` → tout PASS ; `scripts/construire.sh` → « Build complete! ».
- [ ] **Step 3:** installer (`pkill -x NotesReunion; ditto "build/Notes Réunion.app" "/Applications/Notes Réunion.app"; open "/Applications/Notes Réunion.app"`), ouvrir `notes-reunion://bibliotheque`.
- [ ] **Step 4: scénario de vérification à la main** (outil computer-use sur la fenêtre Bibliothèque) : les 3 notes existantes sont dans « À ranger » ; créer le client « Essai », un projet « Démo » ; glisser une note dessus ; la renommer ; renommer le client (le chemin suit) ; supprimer le projet (la note revient dans « À ranger », toujours présente) ; recherche « budget » montre les chemins. Puis déposer `essais/audio/reference-tts.wav` dans le dossier iCloud `À traiter` et vérifier qu'après traitement le bandeau de suggestion apparaît et que [Ranger] range la note.
- [ ] **Step 5:** captures serrées de la fenêtre (`screencapture -x -o -l <id>`) dans `docs/captures/organisateur/` : arbre, bandeau de suggestion, recherche ; regarder chaque capture (rien de coupé ni de chevauché). Puis supprimer le client « Essai » de test.
- [ ] **Step 6:** commit « Organisateur : bibliothèque rangée par client et projet ».

### Task 6: Clôture

- [ ] **Step 1:** `00-PLAN.md` : ligne de statut datée (ce qui marche, preuves), prochaine action (design visuel), 5 lignes de formation ; leçon dans `lessons.md` si un piège a coûté du temps.
- [ ] **Step 2:** commit « Organisateur terminé : plan à jour ».
