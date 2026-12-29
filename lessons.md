# Leçons : Notes Réunion

1. `claude -p` sans `--safe-mode` charge le CLAUDE.md global, les hooks et les MCP de Romain : ×277 sur le quota et des réponses teintées par ses consignes perso. Toujours `--safe-mode` pour un appel d'appli.
2. Le JSON de `claude -p --output-format json` contient `credential_expires_at` : ne jamais stocker le JSON brut, seulement `result`.
3. La vitesse brute d'Apple (×59) cache des erreurs sur les chiffres et les échéances : juger un moteur de transcription sur un texte de référence qui contient chiffres, noms et dates, pas sur l'impression de lecture.
4. Sur M1, whisper.cpp est limité par le GPU : beam 1 n'accélère pas (116 s contre 111 s) et dégrade le WER ; garder beam 5.
5. ffmpeg `-f avfoundation -i ":0"` vise le premier périphérique de la liste (ici BlackHole) : toujours lister les périphériques avant un essai micro.
6. Le RSS d'un client Speech ne mesure rien : le travail tourne dans le service `localspeechrecognition`, c'est lui qu'il faut mesurer.
7. Le format annoncé par un tap Core Audio (`kAudioTapPropertyFormat`) peut mentir sur la cadence (48 kHz annoncés, 44,1 kHz livrés) : prendre `kAudioDevicePropertyNominalSampleRate` du périphérique agrégé, et toujours vérifier le débit réel d'un fichier (octets par seconde) pendant un essai.
8. Une étape qui peut attendre une autorisation macOS (création du tap) décale les pistes : aligner chaque piste sur le micro juste avant son premier échantillon.
9. `MenuBarExtra` ne s'ouvre qu'au clic réel (bouton sans action) : pour piloter le panneau, NSStatusItem + NSPopover.
10. Un Form SwiftUI dans une NSWindow faite à la main n'a pas de hauteur propre : fixer la taille, et toujours regarder une capture de chaque fenêtre.
11. Captures d'écran pour un livrable : cadrer serré sur l'appli, l'écran de Romain peut montrer des données privées (une clé était visible derrière le panneau).
12. Signature ad hoc = autorisations macOS (micro, son) redemandées à chaque construction ; un certificat local auto-signé (non approuvé, suffisant pour `codesign`) donne une identité stable.
13. La VAD de whisper coûte 0,6 point de WER (4,0 % contre 3,4 %) mais supprime les phrases inventées sur les silences : indispensable sur la piste du son de l'ordinateur, souvent muette.
14. `echo` de zsh transforme `\n` en vrai retour à la ligne : un faux binaire qui imprime du JSON passe par `print -r --`.
15. Le panneau Browser refuse une page `file://` de plusieurs Mo : pour vérifier une note, la servir en local (`python3 -I -m http.server --bind 127.0.0.1`).
16. Romain ne veut jamais de transcription mot à mot dans ce qu'il lit : la sortie est une synthèse écrite illustrée de schémas, ou des slides. La transcription reste un fichier interne (reprises, recherche), jamais affichée.
17. Un PDF fait par WKWebView capture l'état du moment : remettre le marqueur « page prête » à faux avant de recharger, puis attendre qu'il repasse à vrai ; et toujours regarder chaque page en vignettes (un graphique trop haut part seul sur la page suivante).
18. Tester une page WKWebView avec une fenêtre en arrière-plan ment : WebKit fige le rendu des fenêtres cachées (page vide, Markdown brut). Vérifier l'affichage fenêtre au premier plan avant de chercher un bug.
19. Tout écrivain de `meta.json` passe par `DossierNote.modifier` (verrouillé, relit avant d'écrire) : un `enregistrer(n.meta)` sur une copie ancienne efface le rangement fait entre-temps.
20. Appli de barre des menus (LSUIElement) : sans `applicationShouldHandleReopen`, un clic sur l'icône dans le Finder ne montre rien et Romain croit qu'elle ne s'ouvre pas. Toujours ouvrir une fenêtre au lancement manuel et au clic sur l'icône.
22. Design de l’appli (29/12/2026) : style Mac natif et simple, composants et police du système. « Copier les grands » veut dire prendre leurs fonctions absentes chez nous, jamais leur habillage ; pas de charte Liberum, de fond travaillé ni de carte colorée dans Meeting Note.
23. Icône Icon Composer : dessiner en formes pleines, jamais en traits (`stroke`). `actool` remplit les traits alors que l'aperçu `ictool` les montre bien ; contrôler l'icône extraite de l'appli construite avant d'installer.
