#!/bin/zsh
# Builds the macOS app.
#   ./build-mac.sh                          Apps/InsertDisc.app: opens any supported game
#   ./build-mac.sh <game.json> <game dir>   private copy with your own game inside (do not distribute it)
set -e
cd "$(dirname "$0")"
FICHA=$1; DATOS=$2; NOMBRE=InsertDisc; ID=io.github.emiliomunozp.insertdisc; ICONO=icon.png
if [[ -n "$FICHA" ]]; then
  [[ -d "$DATOS" ]] || { echo "Missing game folder"; exit 1; }
  NOMBRE=$(plutil -extract title raw "$FICHA"); ID="$ID.${${FICHA:h}:t:l}"
  [[ -f "${FICHA:h}/icon.png" ]] && ICONO="${FICHA:h}/icon.png"
fi
swift build -c release --arch arm64 --arch x86_64 --product InsertDisc
BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
APP="Apps/$NOMBRE.app"; TMP=$(mktemp -d); C="$TMP/c/Contents"
mkdir -p "$C/MacOS" "$C/Resources" "$TMP/i.iconset" Apps
cp "$BIN/InsertDisc" "$C/MacOS/"
[[ -z "$DATOS" ]] || cp -R "$DATOS" "$C/Resources/Game"
for s in 16 32 128 256 512; do
  sips -z $s $s "$ICONO" --out "$TMP/i.iconset/icon_${s}x$s.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$ICONO" --out "$TMP/i.iconset/icon_${s}x$s@2x.png" >/dev/null
done
iconutil -c icns "$TMP/i.iconset" -o "$C/Resources/icon.icns"
cat > "$C/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NOMBRE</string>
<key>CFBundleDisplayName</key><string>$NOMBRE</string>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleExecutable</key><string>InsertDisc</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>es</string></array>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.games</string>
</dict></plist>
P
if [[ -n "$FICHA" ]]; then
  plutil -insert GameHelp -string "$(plutil -extract help raw "$FICHA")" "$C/Info.plist"
else
  plutil -insert CFBundleDocumentTypes -json '[{"CFBundleTypeName":"Director game","CFBundleTypeRole":"Viewer","LSHandlerRank":"Alternate","CFBundleTypeExtensions":["exe","EXE","dxr","DXR","dir","DIR"]}]' "$C/Info.plist"
fi
xattr -cr "$TMP/c"
codesign --force --sign - "$TMP/c"
rm -rf "$APP"; mv "$TMP/c" "$APP"; rm -rf "$TMP"
echo "Built: $APP"
