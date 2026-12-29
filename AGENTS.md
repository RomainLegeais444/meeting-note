# Meeting Note : consignes pour Claude Code, Codex et les autres agents

Meeting Note enregistre les réunions et les appels sur le Mac, les transcrit sur place, puis Claude Code ou Codex en rédige une note.

## Installer ou mettre à jour pour l'utilisateur

Fais tout toi-même et parle simplement : l'utilisateur ne code pas forcément. Il faut être sur son Mac, pas dans un environnement distant.

1. Télécharge le script, lis-le, puis regarde la configuration du Mac (cette commande n'installe rien) :
   ```bash
   curl -fsSL https://raw.githubusercontent.com/RomainLegeais444/meeting-note/main/installer.sh -o /tmp/installer-meeting-note.sh
   bash /tmp/installer-meeting-note.sh --config
   ```
2. Adapte-toi au résultat :

   | Résultat | Ce que tu fais |
   |---|---|
   | `macos` inférieur à 26 ou `puce_apple=non` | Arrête-toi et explique que l'appli ne marche pas sur ce Mac |
   | `deja_installee` avec un chemin | C'est une mise à jour : les notes et les réglages restent. Vérifie avec l'utilisateur qu'aucun enregistrement n'est en cours |
   | `homebrew=non` et `whisper=non` | Dis à l'utilisateur, avant de lancer : « Je vais aussi installer Homebrew, un outil gratuit qui donne la meilleure transcription. Une fenêtre va s'ouvrir : clique sur Continuer et tape le mot de passe de ton Mac. » Ne lui demande jamais ce mot de passe dans la conversation. S'il ne veut pas, ou s'il n'est pas administrateur du Mac, ajoute `--sans-homebrew` : l'appli utilisera la transcription d'Apple, moins sûre sur les chiffres et les dates |
   | `modele_transcription=non` | Préviens que le modèle de transcription pèse 574 Mo. Il faut 3 Go libres |
   | `claude_code=oui` | Claude Code rédigera les notes. Codex prend le relais s'il est absent ou pas connecté |
   | `claude_code=non` et `codex=oui` | Codex rédigera les notes. Vérifie avec `codex login status` ; pas connecté : l'utilisateur tape lui-même `codex login` |
   | `claude_code=non` et `codex=non` | Continue, mais préviens : les réunions seront transcrites et pas rédigées. Propose d'installer Claude Code (https://code.claude.com) ou Codex (https://developers.openai.com/codex) ; il se connecte lui-même à son compte |

3. Lance l'installation en arrière-plan et lis ce qu'elle affiche au fur et à mesure : elle peut durer 20 minutes. Elle n'utilise pas Xcode. Quand une ligne 👉 apparaît, transmets-la tout de suite à l'utilisateur : le script attend son geste, puis continue seul.
   ```bash
   bash /tmp/installer-meeting-note.sh
   ```
4. Vérifie : `pgrep -x NotesReunion` doit répondre un numéro. Si macOS bloque l'appli, l'utilisateur va dans Réglages Système, « Confidentialité et sécurité », et clique sur « Ouvrir quand même ».
5. Propose l'ouverture automatique à chaque session. S'il accepte : `open "notes-reunion://ouverture-session?activer=oui"`.
6. Termine par ces trois phrases : l'icône micro est dans la barre des menus ; ⌥⌘R démarre ou termine un enregistrement ; au premier enregistrement, macOS demande l'accès au micro et au son de l'ordinateur, il faut accepter.

## Règles

1. N'accorde jamais une autorisation macOS à la place de l'utilisateur, et ne lui demande ni mot de passe ni identifiant.
2. Ne lis pas ses enregistrements ni ses notes (`~/Library/Application Support/NotesReunion/notes`) sans qu'il le demande.
3. Ne supprime jamais `~/Library/Application Support/NotesReunion` : ses notes y sont.
4. Rappelle-lui de prévenir les personnes enregistrées.

## En cas de problème

1. Le journal de l'appli : `~/Library/Application Support/NotesReunion/journal.log`.
2. Le script s'arrête avec « Un enregistrement est en cours » : l'utilisateur le termine, puis tu relances.
3. « Homebrew n'a pas été installé » : la fenêtre a été fermée ou le délai est passé. L'appli marche déjà, relance quand l'utilisateur est devant son Mac.
4. La relance est sans risque : ce qui est déjà là est gardé.

## Modifier le code

Il faut Xcode. `swift test` lance les tests, `scripts/installer.sh` compile et installe, `scripts/paquet.sh` fabrique le fichier à télécharger. Ne change ni l'identifiant `studio.liberum.notesreunion`, ni les liens `notes-reunion://`, ni le dossier de données : les autorisations et les notes en dépendent.
