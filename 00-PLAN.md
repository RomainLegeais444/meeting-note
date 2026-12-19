# 00-PLAN : Notes Réunion

## Cap
Appli Mac native : raccourci clavier, enregistrement avec pause, transcription locale, synthèse de réunion par Claude (abonnement, 0 €), bibliothèque visuelle. Cahier des charges : `BRIEF.md`. Plan d'implémentation : `docs/superpowers/plans/2026-12-09-notes-reunion.md`.

## Prochaine action
Design visuel de l'appli (chantier mis en attente par Romain après l'organisateur). Côté Romain : essai à la main (raccourcis ⌥⌘R/⌥⌘P, bouton Importer, une vraie réunion, ranger quelques notes), puis premier vrai enregistrement d'appel pour l'import depuis Notes (AppleScript).

## Statut
09/12/2026 : dossier créé, cahier des charges validé par Romain, construction confiée à une session dédiée.
09/12/2026 : plan écrit ; étape 1 (essais) terminée, détail chiffré dans `essais/RESULTATS.md`.
09/12/2026 : étape 2 (enregistreur) terminée : appli dans la barre des menus, ⌥⌘R/⌥⌘P, pause sans couper le fichier, son de l'ordinateur, détection d'appel, récupération après plantage. Copie de travail installée dans /Applications (l'installateur complet vient à l'étape 4). Captures : `docs/captures/etape2/`.
09/12/2026 : étape 3 (chaîne de traitement) terminée : whisper + VAD, deux pistes « Moi » / « Interlocuteur » avec retrait de l'écho, synthèse par `claude -p`, découpage des longues réunions, file persistante avec reprises, note HTML autonome. 49 tests verts. Preuves : audio réel de 10 min traité en 162 s (whisper 146 s, Claude 15 s) ; enregistrement réel à deux pistes de 2 min traité en 52 s, écho retiré à 100 %, WER 3,4 % de bout en bout ; relance d'une note en 7 s sans refaire la transcription. Captures : `docs/captures/etape3/`.
09/12/2026 : étape 4 (bibliothèque et installation) terminée : fenêtre Bibliothèque (liste, recherche sans accents, Présenter, Rédiger à nouveau, Finder, corbeille), note sans transcription (synthèse illustrée + slides), export PDF note (A4) et slides (paysage, une section par page, graphique à côté de son texte), import par bouton et dossier iCloud `Notes Réunion/À traiter`, ouverture à la session, `scripts/installer.sh`. 55 tests verts. Preuves : PDF slides 9 pages et note 4 pages en thème clair, sans page blanche ; import iCloud réel d'un audio de 1 min 54 : repéré en 21 s, note prête 35 s plus tard (whisper 25 s), original rangé dans `Importés`. Captures : `docs/captures/etape4/`.
09/12/2026 : organisateur terminé (conception `docs/superpowers/specs/2026-12-09-organisateur-design.md`, plan `docs/superpowers/plans/2026-12-09-organisateur.md`, commits 9ec8324 à f19d6bd) : bibliothèque à trois colonnes (À ranger, Récentes, clients › projets, Interne), création, renommage sur place, glisser-déposer, suppression sans perte de note, recherche avec chemin « Client › Projet ». Claude propose le rangement dans l'appel de synthèse (aucun appel en plus) ; rien n'est rangé sans clic. 72 tests verts. Preuves : glisser-déposer, renommage (titre gardé après « Rédiger à nouveau »), création de client, bandeau « Ranger dans Interne › Point hebdomadaire ? » sur un import réel, recherche, vérifiés dans l'appli. Relecture indépendante : 5 défauts corrigés, 5 mineurs notés (liste dans le commit f19d6bd et ci-dessous). Captures : `docs/captures/organisateur/`.
   Mineurs reportés : renommage pendant la toute fin du traitement (la page peut garder le titre de Claude), note d'un projet supprimé sans nouvelle suggestion, espaces internes non fusionnés et client « Interne » accepté, copie `.abime` sans alerte, dépôt vide compté réussi.

09/12/2026 : icône de l'appli faite (piste A « la note qui écoute », version petite taille pour 16 et 32 px), maîtres dans `docs/design/icone/` et projet studio `icone-notes-reunion` ; un clic sur l'icône ouvre la Bibliothèque (commits ec954c1, 1910149).

09/12/2026 : appli renommée « Lib Meeting Notes » (sous-titre GitHub : local meeting notes for Mac, powered by Claude), décision de Romain. Gardés exprès : identifiant `studio.liberum.notesreunion` (autorisations), liens `notes-reunion://`, dossier `Application Support/NotesReunion`, exécutable `NotesReunion`. Dossier iCloud déplacé une fois vers `Lib Meeting Notes/`.

19/12/2026 : appli renommée « Meeting Note » (décision de Romain), dépôt GitHub renommé `meeting-note`. Mêmes éléments gardés exprès. Dossier iCloud déplacé une fois de `Lib Meeting Notes/` vers `Meeting Note/` ; l'installateur met l'ancienne appli à la corbeille. Installée : `/Applications/Meeting Note.app`.

## Reprise après /clear (état au 09/12/2026, organisateur fait, design visuel à lancer)
0. Prochain chantier : design visuel (passer par le skill de brainstorming : Romain n'a pas encore dit ce qui lui déplaît ; surfaces = note et slides/PDF, bibliothèque à 3 colonnes, panneau barre des menus, réglages, icône à faire dans le studio visuels). Organisateur : `Sources/NotesCore/{Organisation,Rangement,ArbreBibliotheque}.swift`, `Sources/NotesReunion/Vues/BarreLaterale.swift`, modèle dans `VueBibliotheque.swift` ; données `~/Library/Application Support/NotesReunion/organisation.json`. Tester l'interface fenêtre au premier plan (leçon 18). Étape 4 faite (voir Statut). Commandes sans clic : `notes-reunion://bibliotheque[?note=<dossier>]`, `://importer`, `://exporter?note=…&format=slides|note&vers=….pdf`, `://ouverture-session?activer=oui|non`. Vérifier un PDF : rendre chaque page en vignette avec PDFKit (planche), regarder thème, coupures, page blanche finale. Points à surveiller : une fois, la page de la note est restée vide à l'ouverture de la bibliothèque juste après un import (fenêtre inactive), non reproduit ensuite ; texte des slides PDF un peu petit (le contenu occupe la moitié haute de la page). Import des enregistrements d'appels depuis Notes (AppleScript) en attente d'un premier vrai enregistrement.
   1. Commits : `c0e43e8` (étape 1), `5d8075e` (étape 2). Plan : `docs/superpowers/plans/2026-12-09-notes-reunion.md` ; étape 3 = tâches 3.1 à 3.5 (à détailler avant de coder).
2. Construire et installer pendant le développement : `scripts/construire.sh` puis `pkill -x NotesReunion; ditto "build/Meeting Note.app" "/Applications/Meeting Note.app"; open "/Applications/Meeting Note.app"`. Signature automatique par le certificat « Notes Reunion (local) » (autorisations micro et son déjà accordées par Romain, gardées tant que l'identifiant et le certificat ne changent pas).
3. Pilotage sans clic (tests, captures) : `open "notes-reunion://basculer"`, `://pause`, `://panneau`, `://reglages`. Journal : `~/Library/Application Support/NotesReunion/journal.log`. Notes : `~/Library/Application Support/NotesReunion/notes/<date>/` (`meta.json` état `aTraiter`, `micro.caf`, `systeme.caf`, `audio.m4a`).
4. Captures : `screencapture -x -R 868,0,352,378` pour le panneau (cadrer serré : l'écran de Romain montre des données privées) ; fenêtres par identifiant (`screencapture -l`). L'outil computer-use ne voit pas les applis de barre des menus.
5. Étape 3 (faite, gardé pour mémoire) : `whisper-cli` (brew, 1.9.6) et le modèle `essais/modeles/ggml-large-v3-turbo-q5_0.bin` (non suivi par git, l'installateur devra le télécharger) ; activer la VAD (`--vad`, modèle silero à télécharger) contre les mots inventés sur les silences ; transcrire `micro.caf` (toi) et `systeme.caf` (les autres) séparément pour savoir qui parle ; Claude par la commande de la décision 2 ; ne garder que `result`.
7. Étape 3, fichiers : `Sources/NotesCore/{ProcessusExterne,Transcription,TranscripteurWhisper,Decoupage,ClientClaude,FileTraitement,ChaineTraitement,RenduNote}.swift`, `Sources/NotesReunion/{ServiceTraitement,TranscripteurApple}.swift`, consignes `Ressources/modele-synthese.md` et `modele-morceau.md` (copiées dans Application Support au premier lancement, jamais écrasées), bibliothèques `Ressources/web/` (marked 18.4.1, mermaid 12.4.1, chart.js 4.6.3, licences MIT). Modèles dans `~/Library/Application Support/NotesReunion/modeles/` (large-v3-turbo q5_0 copié depuis `essais/`, VAD `ggml-silero-v6.2.0.bin` de huggingface.co/ggml-org/whisper-vad) : l'installateur de l'étape 4 devra les télécharger. Relance sans clic : `open "notes-reunion://relancer?note=<dossier>"`.
6. Tests en attente côté Romain : raccourcis au clavier et appel réel (point 3 et point 1 de « Ouvert ou bloqué »). Défauts mineurs reportés : création du tap sur le fil principal (l'appli se fige quelques secondes à la toute première autorisation), récupérations lancées en parallèle, notes en échec jamais retentées (la file de l'étape 3 s'en charge).

## Résultats de l'étape 1 (09/12/2026)
| Essai | Résultat |
|---|---|
| whisper.cpp large-v3-turbo q5_0 | 10 min en 111 s (×5,4), 941 Mo de RAM, WER 3,4 % |
| Apple SpeechTranscriber fr_FR | 10 min en 10,2 s (×59), 127 Mo, WER 9,9 %, chiffres et échéances faussés |
| Apple DictationTranscriber | WER 52,8 %, éliminé |
| Son de l'ordinateur (tap Core Audio) | fonctionne, −25,7 dBFS, contenu retrouvé par transcription |
| Détection micro par processus | fonctionne, moins de 0,5 s |
| Enregistrement natif des appels | existe (Téléphone → Notes « Enregistrements d'appels ») |
| `claude -p --safe-mode` | 3,0 s et 0,0037 $ affichés, contre 8,6 s et 1,03 $ sans |

## Décisions actives
1. SwiftUI natif, pas d'Electron (8 Go de RAM). Paquet SwiftPM emballé en `.app` par script.
2. Claude par `claude -p --safe-mode --model sonnet --tools "" --no-session-persistence --output-format json --system-prompt-file modele-synthese.md`, jamais `--bare`, jamais de jeton extrait ; on ne garde que `result`.
3. Appels importants pris sur le Mac ; secours : enregistrement natif de l'iPhone puis import.
4. Transcription : whisper.cpp (`whisper-cli` de brew, modèle large-v3-turbo q5_0, beam 5) en principal, Apple SpeechTranscriber en secours.
5. Son de l'ordinateur : tap Core Audio global + périphérique agrégé privé, recréé si la sortie change.
6. Détection d'appel : surveillance des processus Core Audio qui ouvrent le micro (Téléphone `com.apple.mobilephone`, FaceTime `com.apple.FaceTime`, Zoom, Teams, WhatsApp, Discord, Slack, services `avconferenced`/`callservicesd`). Fin d'appel = fin automatique de l'enregistrement lancé depuis la notification.
7. Enregistrement : deux pistes CAF 16 kHz mono (`micro.caf`, `systeme.caf`) écrites en continu (fsync toutes les 2 s), alignées à chaque pause, mélangées en `audio.m4a` à la fin. Les pistes séparées sont gardées : piste micro = toi, piste système = les autres (base gratuite pour « qui parle » à l'étape 3).
8. Interface : NSStatusItem + popover SwiftUI ; raccourcis Carbon (sans autorisation Accessibilité) ; signature par certificat local « Notes Reunion (local) » créé le 09/12/2026 avec l'accord de Romain.

## Ouvert ou bloqué
1. Test d'un vrai appel par Romain (voix du correspondant captée ? quel processus ouvre le micro ? avec AirPods ?) : appeler sa propre messagerie depuis l'appli Téléphone du Mac, puis dans le Terminal : `~/dev/notes-reunion/essais/test-appel.sh`.
2. Appels : les deux voies coexistent. Par défaut l'appli capte elle-même (micro + son de l'ordinateur, rappel « Préviens que tu enregistres ») ; si Romain lance l'enregistrement natif de Téléphone (annonce entendue des deux côtés), l'étape 4 importera le fichier depuis Notes « Enregistrements d'appels » par AppleScript (à vérifier sur un premier vrai enregistrement).
3. Test des raccourcis au clavier par Romain : ⌥⌘R, attendre 5 s, ⌥⌘P, ⌥⌘P, ⌥⌘R ; l'icône passe rouge, orange, rouge, puis revient au micro.
4. Réglé à l'étape 3 : VAD de whisper activée (+0,6 point de WER, plus de mots inventés sur les silences).
5. Limites connues de l'étape 3 : les voix de l'ordinateur sont toutes « Interlocuteur » (pas de distinction entre plusieurs correspondants, hors V1) ; les deux pistes sont transcrites l'une après l'autre (environ 2× le temps quand le micro reprend tout par le haut-parleur) ; une note dure environ 6 Mo quand elle contient un schéma (mermaid intégré pour rester lisible hors ligne).

## Formation (étape 4, 09/12/2026)
1. Objectif : une bibliothèque qui montre une synthèse illustrée et des slides, exportables en PDF propre, et un import d'audio sans clic.
2. Méthode : une seule page HTML pour tout (lecture, présentation, impression), pilotée par des adresses `notes-reunion://` pour tester sans toucher la souris ; chaque PDF contrôlé page par page en planche de vignettes.
3. Pourquoi ça marche : un seul rendu évite trois versions à maintenir ; les commandes sans clic rendent chaque vérification rejouable en une ligne.
4. Pièges : le PDF capturait la page pendant son rechargement (texte brut) tant qu'un marqueur « page prête » n'était pas remis à faux avant ; un graphique trop haut part seul sur la page suivante, d'où la mise en deux colonnes ; un fichier iCloud doit être stable avant import.
5. Résultat : PDF slides et note nets, import iCloud réel traité en moins d'une minute, 55 tests verts.

## Formation (organisateur, 09/12/2026)
1. Objectif : ranger les réunions par client et par projet sans effort, avec une proposition de Claude validée d'un clic.
2. Méthode : étiquette dans chaque note plutôt que de vrais dossiers (rien ne bouge sur le disque), logique pure testée d'abord (70 puis 72 tests), interface vérifiée en cliquant dans la vraie appli, puis relecture par un agent à contexte vierge.
3. Pourquoi ça marche : la proposition de rangement passe dans l'appel de synthèse déjà payé ; l'étiquette rend renommer et déplacer instantanés et sans risque.
4. Pièges : tester une interface web en arrière-plan ment (WebKit fige les fenêtres cachées, page vide) ; deux écrivains d'un même fichier perdent des écritures sans verrou ; une ligne de liste garde sa hauteur si son identité ne change pas.
5. Résultat : organisateur livré en une session, bandeau de suggestion juste sur un import réel, 5 défauts trouvés par la relecture corrigés avant livraison.
