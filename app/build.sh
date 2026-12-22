#!/bin/sh
# Builds "Keyboard HUD.app" next to this file. With --test PATH it builds the emulator version instead, and with --ui FOLDER the
# version that tests the settings panel. Neither of these has USB code.
cd "$(dirname "$0")" || exit 1
F=../firmware/tool; SHARED="$F/Updater.swift $F/LiveScreen.swift Sources/NowPlaying.swift Sources/Drawing.swift Sources/PlayerScreen.swift Sources/Weather.swift Sources/WeatherScreen.swift Sources/Faces.swift Sources/FaceScreens.swift Sources/Squeeze.swift Sources/Focus.swift Sources/Calendar.swift Sources/Cards.swift Sources/Director.swift Sources/KeyboardScreen.swift"
if [ "$1" = --test ]; then exec swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx26.0" $SHARED $F/PipeLink.swift test/main.swift -o "$2"; fi
ID=local.hud.keyboard; NAME="Keyboard HUD"; LINK="$F/USBLink.swift Sources/GuardedLink.swift"; OUT=.
if [ "$1" = --ui ]; then ID=local.hud.uitest; NAME="HUD UI Test"; LINK="-D UITEST test/ui.swift"; OUT=$2; fi
T=$(mktemp -d); A="$T/$NAME.app"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources" || exit 1
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx26.0" -parse-as-library $SHARED $F/VendorSoftware.swift $LINK Sources/HUD.swift Sources/MenuSymbol.swift Sources/Preview.swift Sources/Parts.swift Sources/FacesView.swift Sources/SettingsView.swift Sources/HUDApp.swift -o "$A/Contents/MacOS/KeyboardHUD" || exit 1
cp Sources/nowplaying.pl "$A/Contents/Resources/" && cp -R Assets/weather-icons "$A/Contents/Resources/" || exit 1
# arm64e and x86_64, because that is what /usr/bin/perl runs as
for a in arm64e x86_64; do clang -O2 -arch $a -mmacosx-version-min=14.0 -fobjc-arc -fvisibility=hidden -dynamiclib -framework AppKit -framework ImageIO Sources/nowplaying.m -o "$T/$a" || exit 1; done
lipo -create "$T/arm64e" "$T/x86_64" -output "$A/Contents/Resources/nowplaying.dylib" && codesign -s - -f "$A/Contents/Resources/nowplaying.dylib" 2>/dev/null || exit 1
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleExecutable</key><string>KeyboardHUD</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSCalendarsFullAccessUsageDescription</key><string>Shows your next event on the keyboard's screen. Your calendar stays on this Mac.</string>
</dict></plist>
P
codesign -s - -f "$A" 2>/dev/null || exit 1                  # replaces the old app only once the new one is complete
rm -rf "$OUT/$NAME.app" && mv "$A" "$OUT/" && rm -r "$T" && echo "built $NAME.app"
