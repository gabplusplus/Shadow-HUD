#!/bin/sh
# Tests the app's own code against the emulated keyboard (about 10 seconds). Never touches a real one.
cd "$(dirname "$0")" || exit 1
L=$(mktemp -d); ./build.sh --test "$L/hud" 2> "$L/build.log" || { cat "$L/build.log"; exit 1; }
python3 -I -c "import sys; sys.path.insert(0, '../firmware/emulator'); import chip" || exit 1
for t in day scroll faces weather cards ended never nap mute frozen other; do ( python3 -I test/test_app.py "$L/hud" $t > "$L/$t.log" 2>&1; echo $? > "$L/$t.rc" ) & done; wait
bad=0; "$L/hud" offline > "$L/offline.log" 2>&1; echo $? > "$L/offline.rc"; for t in offline day scroll faces weather cards ended never nap mute frozen other; do if [ "$(cat "$L/$t.rc")" = 0 ]; then echo "pass  $t"; else echo "FAIL  $t"; tail -5 "$L/$t.log"; bad=1; fi; done; echo "logs: $L"; exit $bad
