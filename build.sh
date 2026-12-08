#!/bin/bash
# Compile l'appli (Apple Silicon + Intel), la signe, et crée le .dmg
# Nécessite Xcode 26 ou les Command Line Tools 26 (pour Liquid Glass).
set -e
cd "$(dirname "$0")"
NAME="Rappel Minuteur"
APP="build/$NAME.app"

rm -rf build && mkdir -p "$APP/Contents/MacOS" build/obj

for ARCH in arm64 x86_64; do
  swiftc -O -parse-as-library -swift-version 5 \
    -target "$ARCH-apple-macos13.0" Sources/App.swift -o "build/obj/app-$ARCH"
done
lipo -create build/obj/app-arm64 build/obj/app-x86_64 -output "$APP/Contents/MacOS/RappelMinuteur"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>fr.perso.rappelminuteur</string>
  <key>CFBundleExecutable</key><string>RappelMinuteur</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.0</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP"

mkdir -p build/dmg && cp -R "$APP" build/dmg/
ln -s /Applications build/dmg/Applications
hdiutil create -volname "$NAME" -srcfolder build/dmg -ov -format UDZO build/RappelMinuteur.dmg
echo "✅ Terminé : $(pwd)/build/RappelMinuteur.dmg"
