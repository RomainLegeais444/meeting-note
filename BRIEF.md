# BRIEF : appli Meeting Note (ex-« Notes Réunion » puis « Lib Meeting Notes », renommée le 19/12/2026)

Décidé avec Romain le 09/12/2026. Ce fichier est la source de vérité du cahier des charges ; toute décision nouvelle va dans `00-PLAN.md`.

## Objectif
Une application Mac native, pour l'usage personnel de Romain, qui fait ce que font Plaud Note ou HeyPocket sans boîtier ni abonnement : un raccourci clavier lance l'enregistrement, on peut le mettre en pause et le reprendre sans couper le fichier, et à la fin l'audio est transcrit sur le Mac puis rédigé par Claude en une belle synthèse de réunion. Toutes les notes sont rangées dans une bibliothèque visuelle, au centre de l'appli.

Romain veut une vraie application avec interface, pas un montage d'outils existants (pas de bot Telegram, pas de raccourci iOS comme solution principale).

## Contraintes fermes
1. Machine : MacBook Apple M1, 8 Go de RAM, macOS 27.2.1, Xcode 27.2, Swift 6.4.2, 21 Go libres. L'appli doit rester légère (pas d'Electron).
2. Coût : 0 €. Aucune API payante. Le moteur IA est Claude via l'abonnement de Romain, en lançant le binaire officiel `claude` non modifié (`~/.local/bin/claude`, 2.1.340) en mode `-p`.
   1. Conforme aux conditions de Claude Code pour un usage individuel (https://code.claude.com/docs/en/legal-and-compliance) : ne jamais lire, copier ni stocker les jetons OAuth ; ne jamais faire passer les demandes d'autres personnes par cet abonnement. Une future version client utilisera la clé API de chaque client.
   2. Ne jamais utiliser `--bare` : l'aide de `claude` indique qu'il n'accepte alors que `ANTHROPIC_API_KEY` (OAuth jamais lu).
   3. Appel recommandé : `claude -p --model sonnet --tools "" --no-session-persistence --output-format json`, transcription envoyée sur l'entrée standard, consigne dans un fichier modèle. Vérifier ces options avec `claude --help` avant de coder.
3. Vie privée : l'audio ne quitte jamais le Mac ; seul le texte transcrit part à Claude.
4. Romain ne code pas : tout s'installe par un script (`scripts/installer.sh`) qui compile, copie l'appli dans `/Applications` et propose le lancement à l'ouverture de session. Chaque procédure qu'il doit faire lui-même : pas à pas, en français.
5. Interface en français, sobre, native (SwiftUI). Icône de l'appli : à créer plus tard dans le studio visuels (`~/dev/studio-visuels`, skill `visuel-html`).

## Fonctions de la V1
1. Icône dans la barre des menus (MenuBarExtra) qui montre l'état : repos, enregistrement (rouge), pause (orange), traitement (roue), erreur.
2. Raccourcis globaux, modifiables dans les réglages : ⌥⌘R démarre ou termine, ⌥⌘P met en pause ou reprend. Préférer une méthode sans autorisation Accessibilité (Carbon `RegisterEventHotKey` ou le paquet `KeyboardShortcuts` de sindresorhus).
3. Enregistrement : micro, plus en option le son de l'ordinateur (voix des participants en visio ou en appel). Pause et reprise dans un seul fichier. Écriture continue sur disque : une coupure de courant ou un plantage ne perd pas plus de quelques secondes. Rappel discret au démarrage, désactivable : « Préviens que tu enregistres ».
4. Appels : Romain prend ses appels importants sur le Mac (relais iPhone, appli Téléphone de macOS). L'appli repère qu'un appel démarre (Téléphone ou FaceTime utilise le micro, via les objets processus de Core Audio) et propose « Enregistrer cet appel ? » en un clic.
5. Import : bouton « Importer un audio » et dossier iCloud surveillé `~/Library/Mobile Documents/com~apple~CloudDocs/Notes Réunion/À traiter` (enregistrements d'appels faits sur l'iPhone et partagés depuis Notes, mémos vocaux).
6. Transcription locale en français. Premier choix : le moteur de reconnaissance vocale d'Apple sur l'appareil (SpeechAnalyzer et SpeechTranscriber, macOS 26 et plus). Solution de secours : whisper.cpp (brew) avec un modèle large-v3-turbo quantifié. Le choix se fait sur mesure (étape 1).
7. Synthèse par Claude : une note HTML autonome (fonctionne sans réseau, bibliothèques embarquées dans l'appli) qui contient, dans cet ordre : titre et date, résumé en 5 lignes, décisions, actions (qui, quoi, quand), points ouverts, puis seulement si la réunion le justifie des schémas (Mermaid), des graphiques (quand il y a des chiffres) et des slides ; la transcription complète en bas, repliée. La consigne vit dans un fichier en français que Romain peut modifier sans coder (`modele-synthese.md`). Si la transcription est trop longue, la découper en morceaux, puis fusionner.
8. Bibliothèque : la fenêtre principale. Liste des notes (date, titre, durée, état), recherche plein texte, affichage de la note (WKWebView), export PDF, suppression vers la corbeille, relance d'un traitement raté.
9. Robustesse : file de traitement persistante (reprise après redémarrage), reprises avec délai sur échec de `claude` ou de la transcription, journal lisible, alerte claire en cas d'échec, aucune note perdue.

## À vérifier à l'étape 1, avant de construire le reste
1. Qualité et vitesse de la transcription Apple en français sur 10 minutes d'audio réel, comparées à whisper.cpp ; mesurer la RAM.
2. Capture du son de l'ordinateur (Core Audio process tap ou ScreenCaptureKit) : visio, appel relayé de l'iPhone dans l'appli Téléphone, avec et sans AirPods.
3. Détection d'un appel en cours sur le Mac.
4. macOS 27 enregistre-t-il déjà les appels dans l'appli Téléphone du Mac ? Indice : la chaîne « Cet appel n'est plus enregistré » existe dans `defaults read com.apple.TelephonyUtilities`. Si oui, l'appli récupère ces enregistrements au lieu de capter le son elle-même.
5. Bascule d'un appel de l'iPhone vers le Mac en cours d'appel : rapportée par la presse pour macOS 26, non documentée par Apple. Romain la teste lui-même lors d'un vrai appel.

## Étapes (chacune vérifiée et montrée à Romain avant la suivante)
1. Essais techniques (liste ci-dessus), résultats chiffrés dans `00-PLAN.md`.
2. Enregistreur : barre des menus, raccourcis, pause et reprise, son de l'ordinateur, détection d'appel.
3. Chaîne de traitement : transcription, synthèse par `claude -p`, file persistante, reprises, journal.
4. Bibliothèque : liste, recherche, affichage, PDF, import, dossier iCloud surveillé, script d'installation.

## Méthode
Règles du CLAUDE.md global de Romain : plan d'abord (`superpowers:writing-plans`), tests là où c'est possible, preuve montrée pour chaque vérification (commande et résultat), captures de l'appli, liste franche de ce qui reste imparfait. Tenir `00-PLAN.md` (statut, décisions, blocages, prochaine action) et `lessons.md` dans ce dossier. À la fin, les 5 lignes de formation (objectif, méthode, pourquoi elle marche, pièges, résultat) dans `00-PLAN.md`.

## Plus tard (hors V1)
Version iPhone avec le même code SwiftUI et les notes synchronisées par iCloud ; copie des synthèses dans Obsidian ; reconnaissance des voix (qui parle) ; offre client Liberum avec la clé API de chaque client.
