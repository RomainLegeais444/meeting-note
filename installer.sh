#!/bin/bash
# Installe ou met à jour Meeting Note, sans Xcode. Si Homebrew manque, ouvre son installeur officiel :
# l'utilisateur y tape lui-même le mot de passe du Mac, puis la suite reprend toute seule.
# Usage : bash installer.sh            installe dans /Applications et ouvre l'appli
#         bash installer.sh --sans-homebrew   garde la transcription d'Apple si Homebrew manque
#         bash installer.sh --config   lit la configuration du Mac, n'installe rien
#         bash installer.sh --essai D  installe l'appli seule dans le dossier D, sans l'ouvrir (contrôle)
set -euo pipefail

DEPOT="https://github.com/RomainLegeais444/meeting-note"
ARCHIVE="${MEETING_NOTE_ARCHIVE:-$DEPOT/releases/latest/download/Meeting-Note.zip}"
# Seule une appli signée avec le certificat du projet est acceptée.
SIGNATURE='identifier "studio.liberum.notesreunion" and certificate leaf = H"12b1944daa377165a7ef24a1476fa6b38ffc06f7"'
SUPPORT="$HOME/Library/Application Support/NotesReunion"
NOM="Meeting Note.app"

ok()   { echo "✓ $1"; }
info() { echo "→ $1"; }
note() { echo "! $1"; }
stop() { echo "✗ $1" >&2; exit 1; }

whisper() { [ -x /opt/homebrew/bin/whisper-cli ] || [ -x /usr/local/bin/whisper-cli ]; }
claude_present() { [ -x "$HOME/.local/bin/claude" ] || [ -x "$HOME/.claude/local/claude" ] || [ -x /opt/homebrew/bin/claude ] || [ -x /usr/local/bin/claude ]; }
codex_present() {
  local c
  for c in "$HOME/.local/bin/codex" "$HOME/.npm-global/bin/codex" "$HOME/.volta/bin/codex" "$HOME/.bun/bin/codex" \
           "$HOME"/.nvm/versions/node/*/bin/codex /opt/homebrew/bin/codex /usr/local/bin/codex /Applications/Codex.app/Contents/Resources/codex; do
    if [ -x "$c" ]; then return 0; fi
  done
  return 1
}
BREW="$(command -v brew || true)"
if [ -z "$BREW" ] && [ -x /opt/homebrew/bin/brew ]; then BREW=/opt/homebrew/bin/brew; fi

if [ "${1:-}" = "--config" ]; then
  oui() { if "$@" >/dev/null 2>&1; then echo oui; else echo non; fi; }
  echo "macos=$(sw_vers -productVersion)"
  echo "puce_apple=$(oui test "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1)"
  echo "disque_libre_go=$(df -g "$HOME" | awk 'NR==2 {print $4}')"
  if [ -d "/Applications/$NOM" ]; then echo "deja_installee=/Applications/$NOM"
  elif [ -d "$HOME/Applications/$NOM" ]; then echo "deja_installee=$HOME/Applications/$NOM"
  else echo "deja_installee=non"; fi
  echo "homebrew=$(oui test -n "$BREW")"
  echo "whisper=$(oui whisper)"
  echo "modele_transcription=$(oui test -f "$SUPPORT/modeles/ggml-large-v3-turbo-q5_0.bin")"
  echo "claude_code=$(oui claude_present)"
  echo "codex=$(oui codex_present)"
  exit 0
fi

HOMEBREW=oui
if [ "${1:-}" = "--sans-homebrew" ]; then HOMEBREW=non; fi
ESSAI=""
if [ "${1:-}" = "--essai" ]; then ESSAI="${2:?dossier manquant après --essai}"; fi

# 1. Le Mac
[ "$(uname -s)" = "Darwin" ] || stop "Meeting Note marche seulement sur Mac."
[ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = "1" ] || stop "Il faut un Mac à puce Apple (M1 ou plus récent)."
VERSION="$(sw_vers -productVersion)"
[ "${VERSION%%.*}" -ge 26 ] || stop "Il faut macOS 26 ou plus récent (ce Mac : $VERSION)."
ok "Mac compatible (macOS $VERSION)"

# 2. L'appli, téléchargée puis vérifiée avant de toucher à quoi que ce soit
TEMP="$(mktemp -d)"
trap 'rm -rf "$TEMP"' EXIT
info "Téléchargement de Meeting Note…"
curl -fsSL --retry 3 -o "$TEMP/appli.zip" "$ARCHIVE" || stop "Téléchargement impossible : $ARCHIVE"
ditto -x -k "$TEMP/appli.zip" "$TEMP/appli"
[ -d "$TEMP/appli/$NOM" ] || stop "Archive inattendue."
codesign --verify --deep --strict -R="$SIGNATURE" "$TEMP/appli/$NOM" 2>/dev/null || stop "Signature inattendue : rien n'a été installé."
ok "Appli téléchargée et signature vérifiée"

if [ -n "$ESSAI" ]; then
  mkdir -p "$ESSAI"; ditto "$TEMP/appli/$NOM" "$ESSAI/$NOM"
  ok "Installée : $ESSAI/$NOM"
  exit 0
fi

DOSSIER="/Applications"
[ -w "$DOSSIER" ] || { DOSSIER="$HOME/Applications"; mkdir -p "$DOSSIER"; }
APPLI="$DOSSIER/$NOM"

# 3. Mise à jour : jamais pendant un enregistrement
if PID="$(pgrep -x NotesReunion)"; then
  if lsof -p "$(echo "$PID" | paste -sd, -)" 2>/dev/null | grep -qiE '\.(caf|wav|m4a)$'; then
    stop "Un enregistrement est en cours. Termine-le, puis relance l'installation."
  fi
  info "Fermeture de la version ouverte…"
  osascript -e 'tell application id "studio.liberum.notesreunion" to quit' >/dev/null 2>&1 || true
  for _ in $(seq 1 60); do pgrep -x NotesReunion >/dev/null || break; sleep 1; done
  if pgrep -x NotesReunion >/dev/null; then stop "Ferme Meeting Note, puis relance l'installation."; fi
fi
if [ -d "$APPLI" ]; then mv "$APPLI" "$TEMP/ancienne.app"; fi
if ! ditto "$TEMP/appli/$NOM" "$APPLI"; then
  rm -rf "$APPLI"
  if [ -d "$TEMP/ancienne.app" ]; then mv "$TEMP/ancienne.app" "$APPLI"; fi
  stop "Copie impossible dans $DOSSIER."
fi
ok "Installée : $APPLI"

# Consigne de rédaction d'une ancienne version : remplacée si elle n'a jamais été modifiée.
for nom in modele-synthese modele-morceau; do
  CONSIGNE="$SUPPORT/$nom.md"
  if [ ! -f "$CONSIGNE" ]; then continue; fi
  case "$(shasum -a 256 "$CONSIGNE" | cut -d' ' -f1)" in
    1869b02b408274351a4ecfbdebf1f64cda2bb3dc28cd5d8114db47833dd7080a|\
    31fd7f7d319d9ef64c9b20140f0a6ef9845fbd9e9d6e5ce0734445a71edfd85f|\
    13026fc1eb061a09a96f36137a7903b8e1cc1941bc38dfe507818531794a205a)
      mv "$CONSIGNE" "$SUPPORT/$nom.ancien.md"
      cp "$APPLI/Contents/Resources/$nom.md" "$CONSIGNE"
      ok "Consigne de rédaction mise à jour ($nom)" ;;
  esac
done

# L'appli s'ouvre tout de suite : elle utilisera le modèle dès qu'il est là.
open "$APPLI"

# 4. Transcription : whisper.cpp si Homebrew est là, sinon la reconnaissance vocale d'Apple
empreinte() { /usr/bin/openssl dgst -sha256 "$1" | awk '{print $NF}'; }
# Un modèle n'arrive à sa place qu'après contrôle de son empreinte : ensuite, sa taille suffit.
telecharger() { # nom url empreinte taille octets
  local f="$SUPPORT/modeles/$1"
  if [ -f "$f" ] && [ "$(stat -f %z "$f")" = "$5" ]; then ok "$1 déjà présent"; return 0; fi
  info "Téléchargement de $1 ($4)…"
  if curl -fsSL --retry 3 -o "$f.part" "$2" && [ "$(empreinte "$f.part")" = "$3" ]; then
    mv "$f.part" "$f"; ok "$1 installé"; return 0
  fi
  rm -f "$f.part"; return 1
}
installer_homebrew() {
  local pkg="$TEMP/Homebrew.pkg" fin signature
  info "Téléchargement de l'installeur officiel de Homebrew (170 Mo)…"
  curl -fsSL --retry 3 -o "$pkg" "https://github.com/Homebrew/brew/releases/latest/download/Homebrew.pkg" || { note "Homebrew : téléchargement impossible."; return 1; }
  # Validé par Apple, et signé par l'équipe de Homebrew (927JGANW46).
  signature="$(pkgutil --check-signature "$pkg" 2>/dev/null || true)"
  [[ "$signature" == *"trusted by the Apple notary service"* && "$signature" == *"1. Developer ID Installer: "*"(927JGANW46)"* ]] || { note "Homebrew : signature inattendue, paquet ignoré."; return 1; }
  open "$pkg"
  echo "👉 Une fenêtre « Homebrew » vient de s'ouvrir : clique sur Continuer, puis tape le mot de passe du Mac. J'attends (15 minutes au plus)…"
  fin=$((SECONDS + 900))
  # Le reçu n'est écrit par macOS qu'à la toute fin de l'installation.
  until pkgutil --pkg-info sh.brew.homebrew >/dev/null 2>&1 && [ -x /opt/homebrew/bin/brew ]; do
    if [ "$SECONDS" -ge "$fin" ]; then note "Homebrew n'a pas été installé."; return 1; fi
    sleep 3
  done
  BREW=/opt/homebrew/bin/brew
  ok "Homebrew installé"
}
if ! whisper && [ -z "$BREW" ] && [ "$HOMEBREW" = oui ]; then installer_homebrew || true; fi
if ! whisper && [ -n "$BREW" ]; then
  info "Installation de whisper.cpp avec Homebrew…"
  NONINTERACTIVE=1 HOMEBREW_NO_ASK=1 "$BREW" install whisper-cpp </dev/null || true
fi
if whisper; then
  mkdir -p "$SUPPORT/modeles"
  if telecharger ggml-large-v3-turbo-q5_0.bin \
       "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin" \
       394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2 "574 Mo" 574041195 &&
     telecharger ggml-silero-v6.2.0.bin \
       "https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v6.2.0.bin" \
       2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987 "1 Mo" 885098; then
    ok "Transcription : whisper.cpp, sur ce Mac"
  else
    note "Modèle non téléchargé : transcription d'Apple en attendant. Relance l'installation pour réessayer."
  fi
else
  note "Transcription : moteur d'Apple, sur ce Mac (chiffres et dates moins sûrs). Pour la meilleure transcription : relance l'installation et laisse-la installer Homebrew."
fi

# 5. Claude Code ou Codex rédige les notes
if claude_present; then
  ok "Claude Code trouvé : il rédigera les notes"
elif codex_present; then
  ok "Codex trouvé : il rédigera les notes (connecté à ton compte ChatGPT)"
else
  note "Ni Claude Code ni Codex : les réunions seront transcrites, mais pas rédigées. Installe l'un des deux : https://code.claude.com ou https://developers.openai.com/codex"
fi

ok "Meeting Note est ouverte : icône micro dans la barre des menus. ⌥⌘R démarre ou termine un enregistrement."
