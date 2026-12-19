#!/bin/sh
# Builds "GH5 Tether.app" in ./build. Usage: ./build.sh [--install]  (--install copies it to /Applications)
set -e
cd "$(dirname "$0")"
# ARCHS="arm64 x86_64" builds a universal app; SIGN_IDENTITY=- signs ad hoc (for release builds).
# RELEASE=1 marks a release build, which checks GitHub for updates by itself. VERSION defaults to the newest tag.
VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//')}"
VERSION="${VERSION:-0.0.0}"
[ "$RELEASE" = 1 ] && RELEASE_FLAG="<true/>" || RELEASE_FLAG="<false/>"
ARCH_FLAGS=""; for a in ${ARCHS:-}; do ARCH_FLAGS="$ARCH_FLAGS --arch $a"; done
swift build -c release --product Tether $ARCH_FLAGS
BIN="$(swift build -c release --product Tether $ARCH_FLAGS --show-bin-path)/Tether"
APP="build/GH5 Tether.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GH5 Tether"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>GH5 Tether</string>
  <key>CFBundleDisplayName</key><string>GH5 Tether</string>
  <key>CFBundleIdentifier</key><string>io.github.bobbymarko.gh5tether</string>
  <key>CFBundleExecutable</key><string>GH5 Tether</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER:-1}</string>
  <key>GH5ReleaseBuild</key>${RELEASE_FLAG}
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.photography</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSCameraUsageDescription</key><string>GH5 Tether connects to your GH5 over USB for live view and capture.</string>
</dict></plist>
PLIST
# Sign with a stable identity so macOS remembers permissions (like camera/removable-volume access)
# across rebuilds. Override with SIGN_IDENTITY=...; falls back to ad-hoc signing if none is found.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"')}"
if [ "$IDENTITY" = "-" ]; then
  codesign --force --deep -s - "$APP"
  echo "Signed ad hoc"
elif [ -n "$IDENTITY" ]; then
  codesign --force --deep -s "$IDENTITY" "$APP"
  echo "Signed with a development identity"
else
  codesign --force --deep -s - "$APP"
  echo "Signed ad hoc (macOS may ask for permissions again after each rebuild)"
fi
echo "Built $APP"
if [ "$1" = "--install" ]; then
  rm -rf "/Applications/GH5 Tether.app" && cp -R "$APP" /Applications/ && echo "Installed /Applications/GH5 Tether.app"
fi
