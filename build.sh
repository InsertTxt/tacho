#!/bin/zsh
# Baut Tacho.app ohne Xcode-Projekt:  ./build.sh
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Tacho.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/Generated

# Zuerst der Helfer: Sein SHA-256 wird in die App einkompiliert (HelperHash.swift),
# damit die App die gebündelte und die installierte Root-Binary prüfen kann.
# Universal-Binary (arm64 + x86_64): Die macOS-13-Version läuft so auch auf Intel-Macs.
clang -O2 -Wall -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 \
  Helper/helper.c -o "$APP/Contents/Resources/tacho-helper"
HASH="$(shasum -a 256 "$APP/Contents/Resources/tacho-helper" | cut -d' ' -f1)"
cat >build/Generated/HelperHash.swift <<SWIFT
// Von build.sh erzeugt: SHA-256 des gebauten Root-Helfers.
enum HelperHash {
    static let sha256 = "$HASH"
}
SWIFT

# Universal-Binary (arm64 + x86_64): zwei dünne Builds, dann lipo. (Mehrere -target-Angaben
# in einem swiftc-Aufruf liefern hier nur den letzten Slice.)
swiftc -O -swift-version 6 -parse-as-library \
  -target arm64-apple-macosx13.0 \
  Sources/*.swift build/Generated/HelperHash.swift -o build/Generated/Tacho-arm64
swiftc -O -swift-version 6 -parse-as-library \
  -target x86_64-apple-macosx13.0 \
  Sources/*.swift build/Generated/HelperHash.swift -o build/Generated/Tacho-x86_64
lipo -create build/Generated/Tacho-arm64 build/Generated/Tacho-x86_64 \
  -output "$APP/Contents/MacOS/Tacho"

# Sprachen: Englisch ist Standard, Deutsch bei deutschem System. Die Texte stehen im Code
# (tr("Deutsch", "English")); die lproj-Ordner melden die Sprachen bei macOS an, damit auch
# Systemtexte (etwa „Abbrechen“/„Cancel“ in Dialogen) zur gewählten Sprache passen.
for lang in en de; do
  mkdir -p "$APP/Contents/Resources/$lang.lproj"
  printf '"CFBundleDisplayName" = "Tacho";\n' >"$APP/Contents/Resources/$lang.lproj/InfoPlist.strings"
done

# Programmsymbol: Icon-Composer-Datei (Liquid Glass) → Assets.car und Tacho.icns.
# macOS 26 nimmt das Glas-Symbol aus Assets.car, ältere macOS-Versionen die Tacho.icns.
# actool gibt es nur mit Xcode; Xcode braucht der Build ohnehin (SwiftUI-Makros wie @State
# liegen nur dort, nicht in den Command Line Tools).
xcrun actool Icon/Tacho.icon --compile "$APP/Contents/Resources" --platform macosx \
  --minimum-deployment-target 13.0 --app-icon Tacho \
  --output-partial-info-plist build/Generated/icon.plist >/dev/null

cat >"$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Tacho</string>
  <key>CFBundleDisplayName</key><string>Tacho</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>de</string></array>
  <key>CFBundleIdentifier</key><string>local.tacho</string>
  <key>CFBundleExecutable</key><string>Tacho</string>
  <key>CFBundleIconFile</key><string>Tacho</string>
  <key>CFBundleIconName</key><string>Tacho</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.4.2</string>
  <key>CFBundleVersion</key><string>7</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

# Hardened Runtime: u. a. keine DYLD_*-Variablen, keine Code-Injektion in die App.
codesign --force --sign - --options runtime "$APP"
echo "Fertig: $APP"

# ./build.sh install  – kopiert die App nach "Programme" und startet sie dort neu.
if [[ "${1:-}" == "install" ]]; then
  # Früherer Name der App: alte Fassung beenden und entfernen.
  pkill -x Stromblick || true
  pkill -x Tacho || true
  sleep 2
  rm -rf /Applications/Stromblick.app /Applications/Tacho.app
  cp -R "$APP" /Applications/
  open /Applications/Tacho.app
  echo "Installiert: /Applications/Tacho.app"
fi

# ./build.sh release  – packt die App als build/Tacho.zip für ein GitHub-Release.
# Wer sie herunterlädt, braucht weder Xcode noch Terminal; nur beim ersten Öffnen einmal
# „Dennoch öffnen“ (die App ist lokal signiert, nicht von Apple beglaubigt).
if [[ "${1:-}" == "release" ]]; then
  rm -f build/Tacho.zip
  ditto -c -k --sequesterRsrc --keepParent "$APP" build/Tacho.zip
  echo "Release-Paket: build/Tacho.zip"
fi
