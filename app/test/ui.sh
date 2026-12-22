#!/bin/sh
# Tests the settings panel without a keyboard. It opens on the screen by itself for about 20 seconds and asks Open-Meteo about Paris and London.
cd "$(dirname "$0")/.." || exit 1
O=$(mktemp -d); ./build.sh --ui "$O" || exit 1; HUD_UI=$O "$O/HUD UI Test.app/Contents/MacOS/KeyboardHUD"; echo "pictures: $O"
