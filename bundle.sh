#!/bin/bash
# Bundle Android Offload Manager (Intel x86_64).
# Jalankan dari folder proyek: ./bundle.sh
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Android Offload Manager"
BIN_NAME="AndroidOffloadManager"
VERSION="1.0.0"
BUILD="1"
APP="$APP_NAME.app"
CONTENTS="$APP/Contents"

echo "==> Build release x86_64"
swift build -c release --arch x86_64 -Xlinker -headerpad_max_install_names
BIN=".build/x86_64-apple-macosx/release/$BIN_NAME"
[ -x "$BIN" ] || { echo "Binary tidak ditemukan: $BIN"; exit 1; }

echo "==> Rakit $APP"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$CONTENTS/Frameworks"
cp "$BIN" "$CONTENTS/MacOS/$BIN_NAME"

cp Sources/AndroidOffloadManager/Resources/qr_paypal.png "$CONTENTS/Resources/"
cp Sources/AndroidOffloadManager/Resources/qr_binance.png "$CONTENTS/Resources/"
cp Sources/AndroidOffloadManager/Resources/app-icon.png "$CONTENTS/Resources/"

echo "==> Ikon .icns dari assets/AOM-Logo.png"
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size assets/AOM-Logo.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z $double $double assets/AOM-Logo.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$CONTENTS/Resources/AppIcon.icns"

echo "==> Info.plist"
cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleExecutable</key><string>$BIN_NAME</string>
    <key>CFBundleIdentifier</key><string>com.cmalf.AndroidOffloadManager</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>© Cmalf-Labs. All rights reserved.</string>
</dict>
</plist>
PLIST

echo "==> Salin dylib libmtp + libusb"
# Salin rekursif: binary -> libmtp -> libusb, semua referensi brew
# ditulis ulang ke @executable_path/../Frameworks.
copy_and_rewrite() {
  local target="$1" lib base
  for lib in $(otool -L "$target" | awk 'NR>1 {print $1}' | grep -E '^(/usr/local|/opt/homebrew)' || true); do
    base="$(basename "$lib")"
    if [ ! -f "$CONTENTS/Frameworks/$base" ]; then
      echo "    $lib -> Frameworks/$base"
      cp "$lib" "$CONTENTS/Frameworks/$base"
      chmod u+w "$CONTENTS/Frameworks/$base"
      install_name_tool -id "@rpath/$base" "$CONTENTS/Frameworks/$base"
      copy_and_rewrite "$CONTENTS/Frameworks/$base"
    fi
    install_name_tool -change "$lib" "@rpath/$base" "$target"
  done
}
copy_and_rewrite "$CONTENTS/MacOS/$BIN_NAME"
# @rpath menunjuk ke Frameworks di dalam .app
add_rpath_once() {
  if ! otool -l "$1" | grep -q "@executable_path/../Frameworks"; then
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$1"
  fi
}
add_rpath_once "$CONTENTS/MacOS/$BIN_NAME"
for dylib in "$CONTENTS/Frameworks/"*.dylib; do
  add_rpath_once "$dylib"
done
chmod +x "$CONTENTS/MacOS/$BIN_NAME"

echo "==> Cek sisa referensi brew"
if otool -L "$CONTENTS/MacOS/$BIN_NAME" "$CONTENTS/Frameworks/"*.dylib 2>/dev/null | grep -E '/usr/local|/opt/homebrew'; then
  echo "GAGAL: masih ada referensi brew di atas" >&2
  exit 1
else
  echo "    bersih"
fi

echo "==> Lisensi pihak ketiga (LGPL libmtp/libusb)"
mkdir -p "$CONTENTS/Resources/Licenses"
for lic in /usr/local/opt/libmtp/COPYING /usr/local/opt/libusb/COPYING \
           /usr/local/share/doc/libmtp/COPYING /usr/local/share/doc/libusb/COPYING; do
  [ -f "$lic" ] && cp "$lic" "$CONTENTS/Resources/Licenses/$(basename "$(dirname "$lic")")-COPYING.txt" && echo "    $lic"
done
ls "$CONTENTS/Resources/Licenses" >/dev/null 2>&1 || echo "    PERINGATAN: teks lisensi tidak ditemukan"

echo "==> Codesign ad-hoc"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP" && echo "    verify OK"

echo ""
echo "Selesai: $APP (versi $VERSION)"
echo "salin App ke /Applications, jalankan dari Finder, buka App, colok HP lalu Connect."
