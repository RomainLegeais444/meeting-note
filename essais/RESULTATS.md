# Étape 1 : résultats des essais (09/12/2026)

Machine : MacBook Air M1, 8 Go, macOS 27.2.1. Scripts dans ce dossier, binaires dans `bin/`, sorties dans `resultats/`.

## 1. Transcription en français

Échantillons : `reel-10min.wav` = 600 premières secondes de une masterclass enregistrée (deux voix humaines) ; `reference-tts.wav` = `reference-tts.txt` (fausse réunion, 336 mots, noms, chiffres, dates) lu par deux voix françaises de `say`, 114 s.

| Moteur | 10 min réelles | Vitesse | RAM au pic | WER référence |
|---|---|---|---|---|
| whisper.cpp 1.9.6, large-v3-turbo q5_0, beam 5 | 111 s | ×5,4 | 941 Mo | 3,4 % |
| whisper.cpp, beam 1 | 116 s | ×5,2 | 867 Mo | 4,0 % |
| Apple SpeechTranscriber (fr_FR) | 10,2 s | ×59 | 127 Mo (service `localspeechrecognition`) + 17 Mo | 9,9 % |
| Apple DictationTranscriber (longDictation) | 5,9 s pour 114 s | ×19 | non mesuré | 52,8 % (perd la moitié des mots) |

Commandes : `/usr/bin/time -l bin/transcrire-apple audio/reel-10min.wav resultats/apple-reel.txt` ; `/usr/bin/time -l whisper-cli -m modeles/ggml-large-v3-turbo-q5_0.bin -l fr -t 4 -f audio/reel-10min.wav -otxt -of resultats/whisper-reel -np` ; `python3 -I wer.py reference-tts.txt resultats/<moteur>-tts.txt`.

Erreurs d'Apple qui changent le sens d'une synthèse : « 4 500 » devient « 450 », « LinkedIn » devient « sur laquelle », « de moitié » devient « de boîtier », « contenus définitifs avant vendredi midi » devient « contenusifs avant » (échéance perdue), mots coupés en fin de segment (« vêtem », « alterternant »). Noms propres sur l'échantillon réel : whisper écrit le nom de la marque citée 7 fois sur 7 correctement, Apple en produit 4 variantes.

Décision : whisper.cpp large-v3-turbo q5_0 (beam 5, par défaut) en moteur principal, lancé comme processus séparé (la RAM est rendue à la fin). Apple SpeechTranscriber en secours (modèle déjà installé, ×59, 127 Mo) si whisper est absent ou échoue. Une réunion d'1 h ≈ 11 min de transcription en arrière-plan.

## 2. Son de l'ordinateur

`bin/capter-systeme resultats/systeme.caf 5` pendant `afplay` : tap Core Audio global (`CATapDescription(stereoGlobalTapButExcludeProcesses:)`) + périphérique agrégé privé, format 48 kHz stéréo Float32, niveau −25,7 dBFS (signal réel), et whisper retrouve la phrase jouée dans le fichier capté. Aucun pilote virtuel (BlackHole, Loopback) nécessaire.

Reste à vérifier pendant un vrai appel (Romain) : la voix du correspondant dans l'appli Téléphone est-elle captée ; comportement avec AirPods (aucun AirPods connecté pendant l'essai ; le changement de sortie impose de recréer le périphérique agrégé).

## 3. Détection d'un appel

`bin/lister-processus-audio --surveiller 7` : un processus qui ouvre le micro apparaît en moins de 0,5 s (`kAudioProcessPropertyIsRunningInput`) et disparaît quand il le libère. Identifiants : Téléphone = `com.apple.mobilephone`, FaceTime = `com.apple.FaceTime`. Reste à vérifier pendant un vrai appel quel processus ouvre le micro (l'appli elle-même ou un service système comme `callservicesd` / `avconferenced`) : `./test-appel.sh` le note.

## 4. Enregistrement natif des appels (macOS 27)

Oui : l'appli Téléphone du Mac enregistre les appels et les range dans Notes, dossier « Enregistrements d'appels » ; les deux interlocuteurs entendent « Cet appel sera enregistré. » (chaîne présente dans `com.apple.TelephonyUtilities`). Source : guide Apple « While on a call in the Phone app on Mac », https://support.apple.com/guide/phoneapp/phn4828a6. Les enregistrements faits sur l'iPhone arrivent aussi dans Notes, synchronisés par iCloud.

Accès : les conteneurs de Notes et de la téléphonie sont protégés (« Operation not permitted ») ; AppleScript vers Notes fonctionne déjà (`osascript -e 'tell application "Notes" to get name of every folder'` → « Maman, Notes, Nouveau dossier, Recently Deleted »). Aucun dossier « Enregistrements d'appels » pour l'instant (aucun appel enregistré). L'export du fichier audio d'une pièce jointe par AppleScript (`save` de la suite standard) reste à vérifier sur un premier vrai enregistrement.

## 5. Appel de Claude

`echo "<question>" | claude -p --safe-mode --model sonnet --tools "" --no-session-persistence --output-format json --system-prompt-file consigne.txt` : `is_error` faux, `result` rempli, 3,0 s, coût affiché 0,0037 $. Sans `--safe-mode` : le CLAUDE.md global, les hooks et les MCP de Romain sont injectés (Claude cite « Romain, mode d'emploi (v7… »), 8,6 s, coût affiché 1,03 $ par appel (×277 sur le quota de l'abonnement). Décision : toujours `--safe-mode` (l'authentification de l'abonnement reste active, l'aide le précise). Le JSON de sortie contient un champ `credential_expires_at` : l'appli ne garde que `result`, jamais le JSON brut.
