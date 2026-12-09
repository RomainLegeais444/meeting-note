#!/bin/zsh
# Compile Lib Meeting Notes et l'emballe en appli : build/Lib Meeting Notes.app
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Lib Meeting Notes.app"
echo "→ Compilation (release)…"
swift build -c release --product NotesReunion
BIN="$(swift build -c release --show-bin-path)/NotesReunion"

echo "→ Assemblage de l'appli…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/NotesReunion"
sed "s/VERSION_CONSTRUCTION/$(date +%Y%m%d%H%M)/" Ressources/Info.plist > "$APP/Contents/Info.plist"
[ -f Ressources/AppIcon.icns ] && cp Ressources/AppIcon.icns "$APP/Contents/Resources/"
[ -d Ressources/web ] && cp -R Ressources/web "$APP/Contents/Resources/"
for f in Ressources/modele-*.md; do cp "$f" "$APP/Contents/Resources/"; done

echo "→ Signature…"
# Certificat local (scripts/creer-certificat.sh) s'il existe, sinon signature ad hoc.
IDENTITE="${NOTES_REUNION_IDENTITE:-$(security find-identity -p codesigning | awk '/"Notes Reunion \(local\)"/ {print $2; exit}')}"
IDENTITE="${IDENTITE:--}"
codesign --force --sign "$IDENTITE" --identifier studio.liberum.notesreunion "$APP"
codesign --verify --strict "$APP"
echo "✓ $APP"
