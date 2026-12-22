#!/bin/sh
# Builds ./screenfw and ./livetest/livetest. With --test it builds an emulator version (no USB code) at the path given instead:
#   build_tool.sh --test PATH            screenfw
#   build_tool.sh --test-live PATH       livetest
cd "$(dirname "$0")" || exit 1
T="tool/Updater.swift tool/VendorSoftware.swift"; L="$T tool/LiveScreen.swift livetest/main.swift"
if [ "$1" = --test ]; then exec swiftc -O tool/main.swift $T tool/PipeLink.swift -o "$2"; fi
if [ "$1" = --test-live ]; then exec swiftc -O $L tool/PipeLink.swift -o "$2"; fi
swiftc -O tool/main.swift $T tool/USBLink.swift -o screenfw && swiftc -O $L tool/USBLink.swift -o livetest/livetest && echo "built $(pwd)/screenfw and livetest/livetest"
