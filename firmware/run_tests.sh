#!/bin/sh
# Offline tests. Nothing here talks to the keyboard: the install tool is built without USB code for this.
#   ./run_tests.sh            everything (about four minutes)
#   ./run_tests.sh firmware   rebuild the patched firmware and test it
#   ./run_tests.sh tool       test the install tool
#   ./run_tests.sh live       test the live-drawing sender
cd "$(dirname "$0")" || exit 1
L=$(mktemp -d); P="python3 -I emulator"
python3 -I -c "import sys; sys.path.insert(0, 'emulator'); import chip" || exit 1
run() { n=$1; shift; ( "$@" > "$L/$n.log" 2>&1; echo $? > "$L/$n.rc" ) & }
if [ -z "$1" ] || [ "$1" = firmware ]; then
  python3 -I build.py || exit 1
  run live-basics    $P/test_live.py basics
  run live-leaving   $P/test_live.py leaving
  run live-speed     $P/test_live.py speed
  run live-knob      $P/test_live.py knob 1 20
  run live-fuzz      $P/test_live.py fuzz 1 25
  run live-timing    $P/test_live.py timing 1 25
  run stock-fixed    $P/test_unchanged.py fixed
  run stock-sessions $P/test_unchanged.py sessions 1 25
  run stock-marks    $P/test_unchanged.py marks 20
  wait
  for i in 0 1 2 3; do run stock-sweep$i $P/test_unchanged.py sweep $i 4; done
  run update-full    $P/test_update.py full
  run update-check   $P/test_update.py selfcheck
  run update-cuts    $P/test_update.py cuts 1 20
  wait
fi
if [ -z "$1" ] || [ "$1" = live ]; then
  ./build_tool.sh --test-live "$L/livetest" || exit 1
  run send-tick1     $P/test_livetest.py "$L/livetest" show 1
  run send-tick2     $P/test_livetest.py "$L/livetest" show 2
  run send-player    $P/test_livetest.py "$L/livetest" player 2
  run send-refuse    $P/test_livetest.py "$L/livetest" refuse
  wait
fi
if [ -z "$1" ] || [ "$1" = tool ]; then
  ./build_tool.sh --test "$L/screenfw" || exit 1
  run start-dormant  $P/test_dormant.py "$L/screenfw" trace 25
  for i in 0 1 2 3; do run start-ruined$i $P/test_dormant.py "$L/screenfw" ruined $i 4; done
  wait
  for i in 0 1 2 3 4 5 6 7; do run tool-zeros$i $P/test_tool.py "$L/screenfw" zeros $i 8; done
  wait
  run tool-normal    $P/test_tool.py "$L/screenfw" normal
  run tool-refuse    $P/test_tool.py "$L/screenfw" refuse
  for i in 1 2 3 4 5 6; do run tool-trouble$i $P/test_tool.py "$L/screenfw" trouble $i 25; done
  wait
fi
bad=0
for f in "$L"/*.rc; do n=$(basename "$f" .rc)
  if [ "$(cat "$f")" = 0 ]; then echo "pass  $n"; else echo "FAIL  $n"; tail -5 "$L/$n.log"; bad=1; fi; done
echo "logs: $L"; exit $bad
