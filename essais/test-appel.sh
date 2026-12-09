#!/bin/zsh
# Test d'un vrai appel (à lancer par Romain PENDANT un appel pris sur le Mac).
# 1. capte 30 s du son de l'ordinateur (voix du correspondant) ;
# 2. note quels processus ouvrent le micro pendant ces 30 s (détection d'appel) ;
# 3. transcrit ce qui a été capté, pour prouver que la voix du correspondant est bien là.
set -u
cd "$(dirname "$0")"
DUREE=${1:-30}
mkdir -p resultats
echo "Capture de $DUREE s en cours… parle et laisse parler le correspondant."
bin/lister-processus-audio --surveiller "$DUREE" > resultats/appel-processus.log &
bin/capter-systeme resultats/appel-systeme.caf "$DUREE" | tee resultats/appel-niveau.log
wait
echo
echo "=== Processus qui ont utilisé le micro ou le haut-parleur pendant l'appel"
cat resultats/appel-processus.log
echo
echo "=== Ce que l'appli a entendu côté correspondant"
ffmpeg -v error -y -i resultats/appel-systeme.caf -ac 1 -ar 16000 resultats/appel-systeme.wav
whisper-cli -m modeles/ggml-large-v3-turbo-q5_0.bin -l fr -f resultats/appel-systeme.wav -np -nt 2>/dev/null
