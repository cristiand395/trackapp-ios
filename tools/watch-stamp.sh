#!/bin/bash
# Número de build común a las dos apps: huella del código del reloj (Shared/ y
# TrackAppWatch/). reinstall.sh e install-watch.sh lo pasan como
# CURRENT_PROJECT_VERSION, y el iPhone avisa si el reloj trae otro número (WatchLink).
# Solo cambia si cambia el código del reloj: tocar solo el iPhone no lo marca desactualizado.
#   tools/watch-stamp.sh   → p. ej. 183746291
set -e
set -o pipefail
cd "$(dirname "$0")/.."
HASH="$(find Shared TrackAppWatch -type f ! -name .DS_Store -print0 | LC_ALL=C sort -z | xargs -0 cat | shasum | cut -c1-7)"
echo $((16#$HASH))
