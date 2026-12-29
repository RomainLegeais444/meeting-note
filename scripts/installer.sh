#!/bin/zsh
# Installe (ou met à jour) Meeting Note : outils, modèles de transcription, appli dans /Applications.
# Pour ceux qui modifient le code (Xcode requis). Sinon : installer.sh à la racine, sans Xcode.
# Usage : scripts/installer.sh   (relançable sans risque : ce qui est déjà là est gardé)
set -euo pipefail
cd "$(dirname "$0")/.."

APPLI="/Applications/Meeting Note.app"
SUPPORT="$HOME/Library/Application Support/NotesReunion"
MODELES="$SUPPORT/modeles"

ok()   { print -P "%F{green}✓%f $1"; }
info() { print -P "%F{blue}→%f $1"; }
stop() { print -P "%F{red}✗ $1%f"; exit 1; }

print -P "%BInstallation de Meeting Note%b\n"

# 1. Outils de compilation d'Apple
xcrun swift --version >/dev/null 2>&1 || stop "Outils de développement absents. Tape : xcode-select --install, accepte, puis relance ce script."
ok "Swift présent"

# 2. Homebrew et whisper.cpp (transcription sur le Mac)
command -v brew >/dev/null 2>&1 || [ -x /opt/homebrew/bin/brew ] || stop "Homebrew absent. Installe-le depuis https://brew.sh puis relance ce script."
BREW="$(command -v brew || echo /opt/homebrew/bin/brew)"
if [ -x /opt/homebrew/bin/whisper-cli ] || [ -x /usr/local/bin/whisper-cli ]; then
  ok "whisper.cpp présent"
else
  info "Installation de whisper.cpp (Homebrew)…"
  "$BREW" install whisper-cpp
  ok "whisper.cpp installé"
fi

# 3. Modèles (téléchargés une fois, vérifiés par empreinte SHA-256)
mkdir -p "$MODELES"
telecharger() { # nom url empreinte taille
  local f="$MODELES/$1"
  if [ -f "$f" ] && [ "$(shasum -a 256 "$f" | cut -d' ' -f1)" = "$3" ]; then ok "$1 présent"; return; fi
  info "Téléchargement de $1 ($4)…"
  curl -fL --progress-bar -o "$f.part" "$2"
  [ "$(shasum -a 256 "$f.part" | cut -d' ' -f1)" = "$3" ] || { rm -f "$f.part"; stop "$1 : fichier corrompu, relance le script."; }
  mv "$f.part" "$f"
  ok "$1 installé"
}
telecharger ggml-large-v3-turbo-q5_0.bin \
  "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin" \
  394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2 "574 Mo"
telecharger ggml-silero-v6.2.0.bin \
  "https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v6.2.0.bin" \
  2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987 "1 Mo"

# 4. Claude Code (rédaction des synthèses par ton abonnement)
if [ -x "$HOME/.local/bin/claude" ] || command -v claude >/dev/null 2>&1; then
  ok "Claude Code présent"
elif [ -x /opt/homebrew/bin/codex ] || command -v codex >/dev/null 2>&1; then
  ok "Codex présent : il rédigera les notes"
else
  print -P "%F{yellow}!%f Claude Code absent : les notes seront transcrites mais pas rédigées."
  print "  Installe-le : curl -fsSL https://claude.ai/install.sh | bash   puis tape « claude » et « /login »."
fi

# 5. Certificat local (garde les autorisations micro et son d'une version à l'autre)
scripts/creer-certificat.sh

# 6. Compilation et copie dans /Applications
scripts/construire.sh
if pgrep -x NotesReunion >/dev/null; then
  info "Fermeture de la version en cours (un enregistrement en cours est terminé et sauvegardé)…"
  osascript -e 'quit app "Meeting Note"' >/dev/null 2>&1 || true
  for i in {1..60}; do pgrep -x NotesReunion >/dev/null || break; sleep 1; done
  pkill -x NotesReunion 2>/dev/null || true
fi
# Anciens noms (« Notes Réunion », puis « Lib Meeting Notes » jusqu'au 19/12/2026) : on quitte et on met l'ancienne appli à la corbeille.
for ANCIEN in "Notes Réunion" "Lib Meeting Notes"; do
  if [ -d "/Applications/$ANCIEN.app" ]; then
    osascript -e "quit app \"$ANCIEN\"" >/dev/null 2>&1 || true
    osascript -e "tell application \"Finder\" to delete POSIX file \"/Applications/$ANCIEN.app\"" >/dev/null 2>&1 || true
  fi
done
ditto "build/Meeting Note.app" "$APPLI"
ok "Appli installée : $APPLI"
open "$APPLI"
sleep 2

# 7. Ouverture à la session
REP=""
read "REP?Ouvrir Meeting Note à chaque ouverture de session ? (o/n) " || true
if [[ "$REP" == [oOyY]* ]]; then
  open "notes-reunion://ouverture-session?activer=oui"; ok "Ouverture à la session activée"
else
  info "Ouverture à la session non activée (modifiable dans les réglages)."
fi

print -P "\n%BC'est prêt.%b ⌥⌘R démarre ou termine un enregistrement, ⌥⌘P met en pause. Icône micro dans la barre des menus."
