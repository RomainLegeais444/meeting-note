#!/bin/bash
# Fabrique le fichier à télécharger : build/telechargement/Meeting-Note.zip (puce Apple).
# La signature doit être celle qu'attend installer.sh, sinon les autorisations sautent à chaque mise à jour.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/construire.sh
app="build/Meeting Note.app"
attendue="$(sed -n "s/^SIGNATURE='\(.*\)'$/\1/p" installer.sh)"
codesign --verify --deep --strict -R="$attendue" "$app" || { echo "Signature différente de celle d'installer.sh"; exit 1; }
sortie="build/telechargement"
mkdir -p "$sortie"
rm -f "$sortie/Meeting-Note.zip"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$sortie/Meeting-Note.zip"
ls -lh "$sortie"
