<img src="docs/icone.png" width="112" alt="Icône de Meeting Note : un micro dont la tête est une feuille de notes">

# Meeting Note

**Local meeting notes for Mac, powered by Claude Code or Codex.**

Une appli Mac native qui enregistre vos réunions et vos appels, les transcrit sur votre Mac, puis en tire une synthèse claire avec Claude Code ou Codex : décisions, actions, points ouverts, schémas et slides. L'équivalent de Plaud ou HeyPocket, sans boîtier et sans abonnement en plus.

Construite entièrement avec Claude Code, par un entrepreneur qui ne code pas. En cours de développement, utilisée tous les jours.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/captures/v0.3/rapport-sombre.png">
  <img src="docs/captures/v0.3/rapport-clair.png" alt="Note rédigée après une réunion : le résumé, puis le fil des sujets avec les décisions, les actions et les questions" width="58%">
</picture>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/captures/v0.3/panneau-sombre.png">
  <img src="docs/captures/v0.3/panneau-clair.png" alt="Enregistrement en cours, avec le champ Mes notes" width="38%">
</picture>

Exemple tiré d'une réunion inventée.

## Ce qu'elle fait

1. **Enregistrer** : ⌥⌘R démarre ou termine, ⌥⌘P met en pause sans couper le fichier. Micro, plus en option le son de l'ordinateur pour entendre les participants d'une visio.
2. **Repérer les appels** : quand FaceTime ou Téléphone prend le micro, l'appli propose de l'enregistrer en un clic.
3. **Transcrire sur le Mac** : whisper.cpp, avec deux pistes séparées (vous et votre interlocuteur) et l'écho retiré. L'audio ne quitte jamais l'ordinateur.
4. **Noter pendant l'appel** : ce que vous tapez dans « Mes notes » est repris tel quel dans la note.
5. **Synthétiser** : seul le texte (avec le nom de votre compte Mac) part à Claude, ou à Codex si vous n'avez pas Claude Code, qui rédige une note : résumé, puis fil de la réunion par sujet, avec décisions, actions et questions à filtrer d'un clic. Elle se range par client et projet. Export en PDF, slides, Markdown ou texte.
6. **Ne rien perdre** : écriture continue sur disque, file de traitement qui reprend après un redémarrage, journal lisible.

Mesuré sur un vrai audio de 10 minutes : note prête en 162 secondes sur un MacBook M1 8 Go. 82 tests automatiques.

## Installer

Il faut un Mac à puce Apple (M1 ou plus récent) et macOS 26 ou plus récent. Pas besoin de Xcode.

### Avec Claude Code ou Codex

Collez cette phrase dans Claude Code ou Codex, sur votre Mac :

```text
Installe Meeting Note sur mon Mac depuis https://github.com/RomainLegeais444/meeting-note en suivant son fichier AGENTS.md.
```

L'IA regarde votre configuration, installe ce qui convient et ouvre l'appli. La même phrase sert à la mettre à jour.

### Dans le Terminal

```bash
curl -fsSL https://raw.githubusercontent.com/RomainLegeais444/meeting-note/main/installer.sh -o /tmp/installer-meeting-note.sh && bash /tmp/installer-meeting-note.sh
```

### Selon votre Mac

| Sur votre Mac | Résultat |
|---|---|
| Avec [Homebrew](https://brew.sh), installé au passage s'il manque | Transcription par whisper.cpp, la plus fiable (574 Mo téléchargés une fois) |
| Si vous refusez Homebrew | Transcription par le moteur d'Apple, moins sûre sur les chiffres et les dates |
| [Claude Code](https://code.claude.com) ou [Codex](https://developers.openai.com/codex), connecté à votre compte | Notes rédigées automatiquement. Les deux : Claude Code rédige, Codex prend le relais s'il n'est pas connecté |
| Ni l'un ni l'autre | Réunions transcrites, mais pas rédigées |

Si Homebrew manque, une fenêtre s'ouvre pendant l'installation : vous y tapez le mot de passe de votre Mac, jamais dans la conversation avec l'IA.

Au premier enregistrement, macOS demande l'accès au micro et au son de l'ordinateur.

## Bon à savoir

1. **Votre propre abonnement** : l'appli lance le programme officiel, `claude -p` ou `codex exec`, sans jamais lire ni stocker vos identifiants. Codex tourne en lecture seule, sans terminal ni recherche web. Côté Claude : c'est prévu pour un usage individuel, conformément aux [conditions de Claude Code](https://code.claude.com/docs/en/legal-and-compliance). Pour une équipe, utilisez une clé API.
2. **Prévenez les personnes enregistrées** : l'appli affiche un rappel au démarrage. Enregistrer quelqu'un à son insu est interdit dans de nombreux pays.
3. **Comment elle a été construite** : le cahier des charges (`BRIEF.md`), le plan (`00-PLAN.md`), les leçons (`lessons.md`) et les mesures (`essais/RESULTATS.md`) sont laissés dans le dépôt. C'est la méthode que j'enseigne : [claude-code-entrepreneur-fr](https://github.com/RomainLegeais444/claude-code-entrepreneur-fr).

## Licence

MIT. Par Romain Legeais, Liberum Studio.
