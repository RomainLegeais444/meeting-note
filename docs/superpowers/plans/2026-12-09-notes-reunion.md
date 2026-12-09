# Notes Réunion : plan d'implémentation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Appli Mac native (barre des menus + bibliothèque) qui enregistre une réunion au raccourci clavier, la transcrit sur le Mac et la fait rédiger par `claude -p` (abonnement) en une note HTML rangée dans une bibliothèque.

**Architecture:** Paquet SwiftPM (`swift build`), une cible bibliothèque `NotesCore` (logique pure, testée par `swift test`) et une cible exécutable `NotesReunion` (SwiftUI, AppKit, Core Audio) ; `scripts/construire.sh` emballe l'exécutable en `.app` (Info.plist, droits, signature ad hoc), `scripts/installer.sh` le copie dans `/Applications`. Données dans `~/Library/Application Support/NotesReunion/notes/<id>/`, une note = un dossier (audio, transcription, synthèse, `meta.json`). Traitement = file persistante (`file.json`) à états, reprise au lancement.

**Tech Stack:** Swift 6.4.2, SwiftUI dans un NSStatusItem + NSPopover (AppKit), AVFoundation (micro, AVAudioFile CAF), Core Audio process taps (son de l'ordinateur, objets processus), Speech (SpeechAnalyzer/SpeechTranscriber) ou whisper.cpp selon l'étape 1, WebKit (WKWebView, PDF), API Carbon `RegisterEventHotKey` (raccourcis), marked + mermaid + chart.js embarqués.

**Spec:** `BRIEF.md` (source de vérité). Résultats d'essais et décisions : `00-PLAN.md`.

## Global Constraints

1. Machine cible : M1, 8 Go de RAM, macOS 27.2.1 ; cible de déploiement macOS 26.0 ; pas d'Electron.
2. Coût 0 € : aucune API payante. Claude = binaire officiel `~/.local/bin/claude` lancé tel quel en `-p`.
3. Jamais `--bare` (coupe l'OAuth). Jamais lire, copier ni stocker de jeton. Appel de base : `claude -p --model sonnet --tools "" --no-session-persistence --output-format json`, transcription sur l'entrée standard, consigne dans `modele-synthese.md` ; `--safe-mode` si l'essai 6 le valide.
4. L'audio ne quitte jamais le Mac ; seul le texte transcrit part à Claude.
5. Interface en français, sobre, SwiftUI natif.
6. Raccourcis par défaut : ⌥⌘R démarre ou termine, ⌥⌘P pause ou reprise ; modifiables ; sans autorisation Accessibilité.
7. Perte maximale en cas de plantage ou coupure : quelques secondes d'audio.
8. Romain ne code pas : tout passe par `scripts/installer.sh` ; toute procédure manuelle est écrite pas à pas en français.

## Review Focus

1. Plantage ou coupure pendant l'enregistrement : au relancement, le fichier CAF partiel est récupéré et mis en file, rien n'est perdu (test : `RecuperationTests.testCafTronqueEstLisible`).
2. `claude` absent, non connecté, quota atteint ou réponse vide : la note passe en « échec » avec un message clair et un bouton Relancer, la transcription reste consultable (test : `SyntheseTests.testEchecClaudeGardeTranscription`).
3. Réunion très longue (2 h, plus de 20 000 mots) : découpage en morceaux puis fusion (test : `DecoupageTests.testDeuxHeures`).
4. Double appui rapide sur ⌥⌘R ou ⌥⌘P pendant une transition : aucun second fichier, aucun état incohérent (test : `EnregistreurEtatTests.testAppuisRepetes`).
5. Fichier iCloud encore en placeholder (`.icloud`) ou fichier en cours de copie dans le dossier surveillé : attendre qu'il soit complet et stable avant import (test : `DossierSurveilleTests.testFichierInstableIgnore`).

---

## Étape 1 : essais techniques (scripts dans `essais/`, résultats dans `00-PLAN.md`)

### Tâche 1.1 : banc de transcription

**Files:**
- Create: `essais/transcrire-apple.swift` (CLI : `swift essais/transcrire-apple.swift <audio> <sortie.txt>`)
- Create: `essais/bench-transcription.sh` (lance les deux moteurs sous `/usr/bin/time -l`, écrit `essais/resultats/transcription.md`)
- Create: `essais/wer.py` (taux d'erreur de mots, normalisation minuscule, ponctuation retirée)

- [ ] Préparer deux échantillons dans `essais/audio/` (non suivis par git) : `reel-10min.wav` = 600 premières secondes de une masterclass enregistrée (deux voix, 16 kHz mono) ; `reference-tts.wav` = texte français connu lu par `say -v` (voix française), pour un WER chiffré contre une référence exacte.
- [ ] `transcrire-apple.swift` : `SpeechTranscriber(locale: fr_FR)`, installation du modèle via `AssetInventory` si absent, `SpeechAnalyzer` sur `AVAudioFile`, ne garde que les résultats finaux ; imprime durée de traitement.
- [ ] Installer whisper.cpp (`brew install whisper-cpp`) et le modèle `ggml-large-v3-turbo-q5_0.bin` (dépôt officiel ggml-org sur Hugging Face) dans `essais/modeles/` (non suivi).
- [ ] Mesurer pour chaque moteur et chaque échantillon : durée réelle, facteur temps réel (durée audio / durée de traitement), RAM maximale (`maximum resident set size` de `time -l`, plus pic du démon Apple via `footprint`/`ps` si le travail est délégué à un processus système), WER sur l'échantillon TTS.
- [ ] Lire les deux transcriptions de l'échantillon réel sur 3 passages et noter les erreurs typiques (noms propres, chiffres, ponctuation, mots anglais).

### Tâche 1.2 : son de l'ordinateur et détection d'appel

**Files:**
- Create: `essais/capter-systeme.swift` (Core Audio process tap global, 10 s vers `essais/resultats/systeme.caf`, niveau RMS imprimé)
- Create: `essais/lister-processus-audio.swift` (liste `kAudioHardwarePropertyProcessObjectList` : PID, bundle ID, `IsRunningInput`, `IsRunningOutput`)

- [ ] Capter 10 s pendant la lecture d'un son par `afplay` ; réussite = RMS nettement au-dessus du silence. Noter l'autorisation demandée par macOS (« Enregistrement audio du système uniquement ») et si un binaire non emballé peut l'obtenir.
- [ ] Lister les processus audio au repos, puis pendant une utilisation du micro (enregistrement de test) ; noter quel processus porte l'entrée lors d'un appel (Téléphone, FaceTime, `callservicesd`, `avconferenced`) : vérification réelle pendant un appel faite par Romain (procédure écrite).

### Tâche 1.3 : enregistrement natif des appels (Téléphone, macOS 27)

- [ ] Chercher où macOS range les enregistrements d'appels (Notes : dossier « Enregistrements d'appels » ; conteneurs `group.com.apple.notes`, `group.com.apple.telephonyutilities.callservicesd`) et ce qui est lisible sans accès complet au disque.
- [ ] Conclure : récupération automatique possible, possible avec accès complet au disque, ou impossible (alors l'appli capte elle-même).

### Tâche 1.4 : appel de Claude

- [ ] Lancer `claude -p --safe-mode --model sonnet --tools "" --no-session-persistence --output-format json --system-prompt-file <consigne>` avec un court texte sur l'entrée standard ; réussite = JSON avec `result` non vide, `is_error` faux, sans jeton lu. Comparer avec et sans `--safe-mode` (CLAUDE.md global injecté ou non).

### Tâche 1.5 : consigner

- [ ] Écrire les chiffres et décisions dans `00-PLAN.md` (moteur retenu, méthode de capture, méthode de détection, appels natifs, options `claude`), une ligne par leçon dans `lessons.md`, commit.
- [ ] Montrer à Romain : tableau chiffré, extraits de transcription, ce qui reste à vérifier pendant un vrai appel. Attendre son accord avant l'étape 2.

---

## Étape 2 : enregistreur

> Écarts décidés pendant l'exécution (09/12/2026) : raccourcis par Carbon `RegisterEventHotKey` plutôt que le paquet KeyboardShortcuts (ses ressources SwiftPM cassent la signature d'une appli emballée par script) ; `NSStatusItem` + `NSPopover` plutôt que `MenuBarExtra` (panneau impossible à ouvrir par programme) ; signature par un certificat local (`scripts/creer-certificat.sh`) pour garder les autorisations entre les versions ; commandes d'URL `notes-reunion://basculer|pause|panneau|reglages`.

Les tâches 2 à 4 sont précisées après l'étape 1 (le moteur et la méthode de capture conditionnent les interfaces) ; l'ossature ci-dessous fixe déjà les noms.

### Tâche 2.1 : squelette du paquet et emballage

**Files:**
- Create: `Package.swift` (cibles `NotesCore`, `NotesReunion`, `NotesCoreTests` ; dépendance `KeyboardShortcuts`)
- Create: `Sources/NotesReunion/App.swift` (`@main struct NotesReunionApp: App`, `MenuBarExtra` + `Window("Bibliothèque")` + `Settings`)
- Create: `Ressources/Info.plist` (`LSUIElement` vrai, `NSMicrophoneUsageDescription`, `NSAudioCaptureUsageDescription`, identifiant `studio.liberum.notesreunion`)
- Create: `scripts/construire.sh` (`swift build -c release`, assemble `build/Notes Réunion.app`, `codesign --sign -`)

- [ ] `swift build` vert, `scripts/construire.sh` produit l'appli, elle se lance et l'icône apparaît dans la barre des menus (capture).
- [ ] Commit.

### Tâche 2.2 : machine à états de l'enregistreur (logique pure, TDD)

**Files:** Create `Sources/NotesCore/EtatEnregistreur.swift`, Test `Tests/NotesCoreTests/EnregistreurEtatTests.swift`

**Interfaces:**
- Produces: `enum EtatEnregistreur { case repos, enregistrement(debut: Date), pause(cumul: TimeInterval), finalisation, erreur(String) }` ; `struct MachineEnregistreur { mutating func basculerEnregistrement() -> [Commande]; mutating func basculerPause() -> [Commande] }` ; `enum Commande { case demarrer, suspendre, reprendre, terminer }`.

- [ ] Tests : repos → ⌥⌘R → enregistrement ; ⌥⌘P → pause → ⌥⌘P → enregistrement ; ⌥⌘R en pause termine ; ⌥⌘P au repos ne fait rien ; appuis répétés pendant `finalisation` ignorés (Review Focus 4). Rouge, code, vert, commit.

### Tâche 2.3 : capture audio sur disque

**Files:** Create `Sources/NotesReunion/Audio/CaptureMicro.swift`, `Sources/NotesReunion/Audio/CaptureSysteme.swift`, `Sources/NotesCore/EcrivainCAF.swift`, Test `Tests/NotesCoreTests/RecuperationTests.swift`

**Interfaces:**
- Produces: `final class EcrivainCAF { init(url: URL, format: AVAudioFormat) throws; func ecrire(_ buffer: AVAudioPCMBuffer) throws }` (PCM 16 bits, 16 kHz mono, écriture immédiate) ; `func recupererCAF(_ url: URL) throws -> TimeInterval` (durée lisible d'un fichier interrompu).
- Micro et son de l'ordinateur écrits dans deux fichiers (`micro.caf`, `systeme.caf`) avec l'heure hôte du premier échantillon ; pause = on cesse d'écrire, aucun nouveau fichier ; mixage en `audio.m4a` à la fin.

- [ ] Test : écrire 3 s, tuer le processus d'écriture (`kill -9` d'un sous-processus de test), `recupererCAF` rend environ 3 s (Review Focus 1). Commit.

### Tâche 2.4 : raccourcis, icône d'état, rappel, détection d'appel

- [ ] `KeyboardShortcuts.Name.basculerEnregistrement` (⌥⌘R), `.basculerPause` (⌥⌘P), enregistreurs dans les Réglages.
- [ ] Icône : repos, rouge, orange, roue, erreur ; notification « Préviens que tu enregistres » désactivable.
- [ ] `DetecteurAppel` : surveille la liste des processus audio (méthode retenue en 1.2), notification « Enregistrer cet appel ? » avec action en un clic.
- [ ] Preuve : captures des 5 états, fichier de 1 min avec pause au milieu, vérifié par `ffprobe`. Montrer à Romain.

## Étape 3 : chaîne de traitement

> Réalisé le 09/12/2026 (détail des choix) : `ProcessusExterne` (lancement avec entrée standard, délai, SIGTERM puis SIGKILL) ; `TranscripteurWhisper` (WAV 16 kHz par `ConvertisseurWAV`, `whisper-cli -oj --vad -vm ggml-silero-v6.2.0.bin`, génériques de sous-titres inventés filtrés) puis `TranscripteurApple` en secours ; pistes `micro.caf` (« Moi ») et `systeme.caf` (« Interlocuteur ») transcrites à part puis fusionnées, l'écho du haut-parleur repris par le micro est retiré (chevauchement ≥ 50 % et mots communs ≥ 50 %) ; `ClientClaude` retire `ANTHROPIC_API_KEY` de l'environnement (abonnement garanti) ; seconde consigne `modele-morceau.md` pour les parties d'une longue réunion, notes de partie gardées dans `parties/` ; mermaid et chart.js intégrés seulement si la note en contient (5,7 Mo épargnés par note) ; page protégée par une CSP sans réseau, HTML brut de la synthèse affiché comme texte ; aucun traitement lancé pendant un enregistrement ; erreurs sans reprise automatique : aucune parole, Claude absent ou déconnecté.

- Tâche 3.1 `Transcripteur` (protocole, implémentation selon l'étape 1) : `func transcrire(_ audio: URL) async throws -> Transcription` (segments horodatés).
- Tâche 3.2 `Decoupage` (TDD) : morceaux de 12 000 mots maximum coupés sur une fin de segment ; test `testDeuxHeures` (Review Focus 3).
- Tâche 3.3 `ClientClaude` : construit l'argv exact de la contrainte 3, entrée standard, délai maximal, analyse du JSON ; tests sur un faux binaire `claude` (script) : succès, `is_error`, sortie vide, délai dépassé (Review Focus 2).
- Tâche 3.4 `FileTraitement` (TDD) : `file.json`, états `attente → transcription → synthese → fait | echec(raison, essais)`, 3 essais espacés de 30 s, 2 min, 10 min, reprise au lancement ; `journal.log` lisible.
- Tâche 3.5 Rendu : `modele-synthese.md` (consigne française éditable, copiée dans Application Support au premier lancement) ; Claude rend du Markdown avec blocs ```mermaid et ```graphique ; l'appli produit `note.html` autonome (marked, mermaid, chart.js intégrés en ligne, transcription repliée en bas).
- Preuve : un audio de 10 min traité de bout en bout, note HTML affichée. Montrer à Romain.

## Étape 4 : bibliothèque et installation

- Tâche 4.1 Liste (date, titre, durée, état), recherche plein texte (titre, synthèse, transcription), affichage WKWebView.
- Tâche 4.2 Export PDF paginé (`WKWebView.printOperation`), suppression vers la corbeille (`FileManager.trashItem`), bouton Relancer.
- Tâche 4.3 Import d'un audio (panneau) et dossier iCloud surveillé `Notes Réunion/À traiter` (test `testFichierInstableIgnore`, Review Focus 5).
- Tâche 4.4 `scripts/installer.sh` : construit, copie dans `/Applications`, propose le lancement à l'ouverture de session (`SMAppService.mainApp`).
- Preuve finale : appli dans `/Applications`, ⌥⌘R et ⌥⌘P fonctionnels, une vraie réunion de test transcrite et synthétisée, visible dans la bibliothèque, PDF exporté. 5 lignes de formation dans `00-PLAN.md`.
- Fait le 09/12/2026 : tâches 4.1 à 4.4 livrées, plus le mode slides (une section `##` = une slide) et l'export PDF slides (paysage). Vérifié : PDF slides et note, import iCloud réel (repéré en 21 s, traité en 35 s), installateur. Reste côté Romain : raccourcis et vraie réunion à la main.
