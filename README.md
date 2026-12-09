# Lib Meeting Notes

**Local meeting notes for Mac, powered by Claude.**

Une appli Mac native qui enregistre vos réunions et vos appels, les transcrit sur votre Mac, puis en tire une synthèse claire avec Claude : décisions, actions, points ouverts, schémas et slides. L'équivalent de Plaud ou HeyPocket, sans boîtier et sans abonnement en plus.

Construite entièrement avec Claude Code, par un entrepreneur qui ne code pas. En cours de développement, utilisée tous les jours.

<p>
<img src="docs/captures/etape2/2-enregistrement.png" alt="Enregistrement en cours dans la barre des menus" width="32%">
<img src="docs/captures/etape3/note-appel-graphique.jpg" alt="Synthèse avec graphique" width="32%">
<img src="docs/captures/organisateur/arbre-et-suggestion.png" alt="Bibliothèque rangée par client et projet" width="32%">
</p>

## Ce qu'elle fait

1. **Enregistrer** : ⌥⌘R démarre ou termine, ⌥⌘P met en pause sans couper le fichier. Micro, plus en option le son de l'ordinateur pour entendre les participants d'une visio.
2. **Repérer les appels** : quand FaceTime ou Téléphone prend le micro, l'appli propose de l'enregistrer en un clic.
3. **Transcrire sur le Mac** : whisper.cpp, avec deux pistes séparées (vous et votre interlocuteur) et l'écho retiré. L'audio ne quitte jamais l'ordinateur.
4. **Synthétiser** : seul le texte part à Claude, qui rédige une note HTML autonome (résumé, décisions, actions, schémas Mermaid, graphiques) et la range par client et projet. Export PDF en note ou en slides.
5. **Ne rien perdre** : écriture continue sur disque, file de traitement qui reprend après un redémarrage, journal lisible.

Mesuré sur un vrai audio de 10 minutes : note prête en 162 secondes sur un MacBook M1 8 Go. 72 tests automatiques.

## Installer

Prérequis : macOS 26 ou plus récent, [Homebrew](https://brew.sh), Xcode, et [Claude Code](https://code.claude.com) connecté à votre compte.

```bash
git clone https://github.com/RomainLegeais444/lib-meeting-notes.git
cd lib-meeting-notes
./scripts/installer.sh
```

L'installeur compile l'appli, installe whisper.cpp, télécharge les modèles de transcription et place l'appli dans Applications. Il peut être relancé sans risque.

## Bon à savoir

1. **Claude par votre propre abonnement** : l'appli lance le programme officiel `claude` en mode `-p`, sans jamais lire ni stocker vos identifiants. C'est prévu pour un usage individuel, conformément aux [conditions de Claude Code](https://code.claude.com/docs/en/legal-and-compliance). Pour une équipe, utilisez une clé API.
2. **Prévenez les personnes enregistrées** : l'appli affiche un rappel au démarrage. Enregistrer quelqu'un à son insu est interdit dans de nombreux pays.
3. **Comment elle a été construite** : le cahier des charges (`BRIEF.md`), le plan (`00-PLAN.md`), les leçons (`lessons.md`) et les mesures (`essais/RESULTATS.md`) sont laissés dans le dépôt. C'est la méthode que j'enseigne : [claude-code-entrepreneur-fr](https://github.com/RomainLegeais444/claude-code-entrepreneur-fr).

## Licence

MIT. Par Romain Legeais, [Liberum Studio](https://liberumstudio.fr).
