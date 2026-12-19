#!/bin/zsh
# Crea la app de macOS de un juego.
#   ./construir.sh Ozzie             app sin datos: pide la carpeta del juego al abrirse
#   ./construir.sh Ozzie <carpeta>   copia personal con tus datos dentro (no la distribuyas)
set -e
cd "$(dirname "$0")"
J=${1:?Falta el nombre del juego, por ejemplo: ./construir.sh Ozzie}; DATOS=$2; F="Juegos/$J"
ICONO="$F/icono.png"; [[ -f "$ICONO" && -n "$DATOS" ]] || ICONO=Motor/icono.png
TIT=$(plutil -extract titulo raw "$F/juego.json")
(cd Motor && swift build -c release --arch arm64 --arch x86_64 --product JuegoApp)
BIN=$(cd Motor && swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
APP="Apps/$TIT.app"; [[ -n "$DATOS" ]] || APP="Apps/$TIT (sin datos).app"; TMP=$(mktemp -d)
mkdir -p "$TMP/c/Contents/MacOS" "$TMP/c/Contents/Resources" "$TMP/i.iconset" Apps
cp "$BIN/JuegoApp" "$TMP/c/Contents/MacOS/Juego"
cp "$F/juego.json" "$TMP/c/Contents/Resources/"
if [[ -n "$DATOS" ]]; then mkdir "$TMP/c/Contents/Resources/Datos"; cp -R "$DATOS/." "$TMP/c/Contents/Resources/Datos/"; fi
for s in 16 32 128 256 512; do
  sips -z $s $s "$ICONO" --out "$TMP/i.iconset/icon_${s}x$s.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$ICONO" --out "$TMP/i.iconset/icon_${s}x$s@2x.png" >/dev/null
done
iconutil -c icns "$TMP/i.iconset" -o "$TMP/c/Contents/Resources/icono.icns"
cat > "$TMP/c/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$TIT</string>
<key>CFBundleDisplayName</key><string>$TIT</string>
<key>CFBundleIdentifier</key><string>local.museos.${J:l}</string>
<key>CFBundleExecutable</key><string>Juego</string>
<key>CFBundleIconFile</key><string>icono</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>es</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSApplicationCategoryType</key><string>public.app-category.kids-games</string>
</dict></plist>
P
xattr -cr "$TMP/c"
codesign --force --sign - "$TMP/c"
rm -rf "$APP"; mv "$TMP/c" "$APP"; rm -rf "$TMP"
echo "Creada: $APP"
