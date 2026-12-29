#!/bin/zsh
# Compile Meeting Note et l'emballe en appli : build/Meeting Note.app
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Meeting Note.app"
echo "→ Compilation (release)…"
swift build -c release --product NotesReunion
BIN="$(swift build -c release --show-bin-path)/NotesReunion"

echo "→ Assemblage de l'appli…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/NotesReunion"
# Sans les symboles de débogage : ils contiennent les chemins du Mac qui compile.
strip -S "$APP/Contents/MacOS/NotesReunion"
sed "s/VERSION_CONSTRUCTION/$(date +%Y%m%d%H%M)/" Ressources/Info.plist > "$APP/Contents/Info.plist"
# Icône Icon Composer (variantes claire et sombre) compilée en Assets.car + AppIcon.icns de secours.
xcrun actool Ressources/AppIcon.icon --compile "$APP/Contents/Resources" --platform macosx \
  --minimum-deployment-target 26.0 --app-icon AppIcon --output-partial-info-plist build/icone-partiel.plist >/dev/null
[ -d Ressources/web ] && cp -R Ressources/web "$APP/Contents/Resources/"
for f in Ressources/modele-*.md; do cp "$f" "$APP/Contents/Resources/"; done

echo "→ Signature…"
# Certificat local (scripts/creer-certificat.sh) s'il existe, sinon signature ad hoc.
IDENTITE="${NOTES_REUNION_IDENTITE:-$(security find-identity -p codesigning | awk '/"Notes Reunion \(local\)"/ {print $2; exit}')}"
IDENTITE="${IDENTITE:--}"
codesign --force --sign "$IDENTITE" --identifier studio.liberum.notesreunion "$APP"
codesign --verify --strict "$APP"
echo "✓ $APP"
