#!/bin/zsh
# Builds the macOS app.
#   ./build-mac.sh                          Apps/InsertDisc.app: opens any supported game
#   ./build-mac.sh <game.json> <game dir>   private copy with your own game inside (do not distribute it)
set -e
cd "$(dirname "$0")"
GAME_JSON=$1; GAME_DIR=$2; NAME=InsertDisc; ID=io.github.emiliomunozp.insertdisc; ICON=icon.png
if [[ -n "$GAME_JSON" ]]; then
  [[ -d "$GAME_DIR" ]] || { echo "Missing game folder"; exit 1; }
  NAME=$(plutil -extract title raw "$GAME_JSON"); ID="$ID.${${GAME_JSON:h}:t:l}"
  [[ -f "${GAME_JSON:h}/icon.png" ]] && ICON="${GAME_JSON:h}/icon.png"
fi
swift build -c release --scratch-path "${SCRATCH:-.build}" --arch arm64 --arch x86_64 --product InsertDisc
BIN=$(swift build -c release --scratch-path "${SCRATCH:-.build}" --arch arm64 --arch x86_64 --show-bin-path)
OUT=${OUT:-Apps}; APP="$OUT/$NAME.app"; TMP=$(mktemp -d); C="$TMP/c/Contents"
mkdir -p "$C/MacOS" "$C/Resources" "$TMP/i.iconset" "$OUT"
cp "$BIN/InsertDisc" "$C/MacOS/"
[[ -z "$GAME_DIR" ]] || cp -R "$GAME_DIR" "$C/Resources/Game"
for s in 16 32 128 256 512; do
  sips -z $s $s "$ICON" --out "$TMP/i.iconset/icon_${s}x$s.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$ICON" --out "$TMP/i.iconset/icon_${s}x$s@2x.png" >/dev/null
done
iconutil -c icns "$TMP/i.iconset" -o "$C/Resources/icon.icns"
cat > "$C/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleDisplayName</key><string>$NAME</string>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleExecutable</key><string>InsertDisc</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>es</string><string>fr</string><string>de</string><string>it</string><string>pt</string><string>ca</string></array>
<key>LSMinimumSystemVersion</key><string>12.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.games</string>
</dict></plist>
P
if [[ -n "$GAME_JSON" ]]; then
  plutil -insert GameHelp -string "$(plutil -extract help raw "$GAME_JSON")" "$C/Info.plist"
  if ES=$(plutil -extract help_es raw "$GAME_JSON" 2>/dev/null); then plutil -insert GameHelpES -string "$ES" "$C/Info.plist"; fi
  if R=$(plutil -extract resume json -o - "$GAME_JSON" 2>/dev/null); then plutil -insert GameResume -json "$R" "$C/Info.plist"; fi
else
  plutil -insert CFBundleDocumentTypes -json '[{"CFBundleTypeName":"Director game","CFBundleTypeRole":"Viewer","LSHandlerRank":"Alternate","CFBundleTypeExtensions":["exe","EXE","dxr","DXR","dir","DIR"]}]' "$C/Info.plist"
fi
xattr -cr "$TMP/c"
codesign --force --sign - "$TMP/c"
rm -rf "$APP"; mv "$TMP/c" "$APP"; rm -rf "$TMP"
echo "Built: $APP"
