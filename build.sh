#!/usr/bin/env bash
# Builds "Tinsel.app" with Apple's Command Line Tools — no Xcode project needed.
#
#   ./build.sh            build into ./build
#   ./build.sh install    build, copy to /Applications and start it
#   ./build.sh setup      make build/Tinsel-Setup.pkg, the double-click installer
#   ./build.sh previews   draw the scene into ./docs
#   ./build.sh icon       redraw Resources/AppIcon.icns
#   ./build.sh clean      remove ./build
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Tinsel"
EXECUTABLE="Tinsel"
BUNDLE_ID="${BUNDLE_ID:-app.tinsel.mac}"
VERSION="1.0.0"
BUILD_NUMBER="$(date +%Y%m%d%H%M)"
MIN_MACOS="14.0"
ARCHS="${ARCHS:-$(uname -m)}"   # e.g. ARCHS="arm64 x86_64" for a universal build

BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Swift compiler not found. Install Apple's Command Line Tools first:" >&2
  echo "  xcode-select --install" >&2
  exit 1
fi
SDK="$(xcrun --sdk macosx --show-sdk-path)"

# compile <output> -- <sources...>
compile() {
  local out="$1"; shift 2
  local slices=()
  for arch in $ARCHS; do
    local slice="$BUILD_DIR/obj/$EXECUTABLE-$arch"
    mkdir -p "$(dirname "$slice")"
    xcrun swiftc -sdk "$SDK" -target "$arch-apple-macos$MIN_MACOS" \
      -swift-version 5 -O -parse-as-library -module-name TinselApp "$@" -o "$slice"
    slices+=("$slice")
  done
  mkdir -p "$(dirname "$out")"
  if [[ ${#slices[@]} -gt 1 ]]; then
    lipo -create "${slices[@]}" -output "$out"
  else
    cp "${slices[0]}" "$out"
  fi
}

build() {
  echo "→ Building $APP_NAME ($ARCHS)"
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  compile "$APP/Contents/MacOS/$EXECUTABLE" -- Sources/App/*.swift
  sed -e "s/__BUNDLE_ID__/$BUNDLE_ID/g" -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD_NUMBER/g" \
    Resources/Info.plist > "$APP/Contents/Info.plist"
  printf 'APPL????' > "$APP/Contents/PkgInfo"
  [[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
  echo "  • signing (ad-hoc, for this Mac)"
  codesign --force --sign - --timestamp=none "$APP"
  codesign --verify --strict "$APP"
  echo "✓ Built $APP"
}

install_app() {
  build
  local dest="$INSTALL_DIR/$APP_NAME.app"
  echo "→ Installing to $dest"
  # Only ever replace a copy of this app — never another app with the same name.
  if [[ -e "$dest" ]]; then
    local existing_id
    existing_id="$(defaults read "$dest/Contents/Info" CFBundleIdentifier 2>/dev/null || true)"
    if [[ "$existing_id" != "$BUNDLE_ID" ]]; then
      echo "✗ $dest already exists and is a different app (${existing_id:-unknown}). Leaving it alone." >&2
      echo "  Install somewhere else instead, e.g.: INSTALL_DIR=~/Applications ./build.sh install" >&2
      exit 1
    fi
    osascript -e "with timeout of 3 seconds" \
      -e "if application id \"$BUNDLE_ID\" is running then tell application id \"$BUNDLE_ID\" to quit" \
      -e "end timeout" >/dev/null 2>&1 || true
    # If the running copy doesn't quit (it can be stuck), stop it: only the copy running from here.
    local tries=0
    while pgrep -f "^$dest/Contents/MacOS/" >/dev/null && (( tries < 30 )); do
      sleep 0.1; (( tries += 1 ))
    done
    pkill -f "^$dest/Contents/MacOS/" 2>/dev/null || true
    sleep 0.3
    rm -rf "$dest"
  fi
  mkdir -p "$INSTALL_DIR"
  ditto "$APP" "$dest"
  local lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  "$lsregister" -u "$PWD/$APP" >/dev/null 2>&1 || true
  "$lsregister" -f "$dest" >/dev/null 2>&1 || true
  open "$dest"
  echo "✓ Installed. Look for the snowflake in the menu bar."
}

# The setup file people download. It works on Apple silicon and Intel Macs.
setup() {
  ARCHS="arm64 x86_64"
  build
  echo "→ Making the setup file"
  local work="$BUILD_DIR/setup" parts="Resources/Installer"
  rm -rf "$work" && mkdir -p "$work/root" "$work/resources"
  ditto --norsrc --noextattr "$APP" "$work/root/$APP_NAME.app"
  cp "$parts/welcome.html" "$parts/conclusion.html" "$work/resources/"
  sed -e "s/__VERSION__/$VERSION/g" "$parts/distribution.xml" > "$work/distribution.xml"
  # Always install into the Applications folder, even if another copy is somewhere else.
  pkgbuild --quiet --analyze --root "$work/root" "$work/parts.plist"
  plutil -replace 0.BundleIsRelocatable -bool NO "$work/parts.plist"
  plutil -replace 0.BundleIsVersionChecked -bool NO "$work/parts.plist"
  pkgbuild --quiet --root "$work/root" --component-plist "$work/parts.plist" --scripts "$parts/scripts" \
    --identifier "$BUNDLE_ID.setup" --version "$VERSION" --install-location /Applications "$work/$APP_NAME.pkg"
  productbuild --quiet --distribution "$work/distribution.xml" --resources "$work/resources" \
    --package-path "$work" "$work/named.pkg"
  # Pack it again without file owners, which would include the name of whoever built it.
  local out="$PWD/$BUILD_DIR/$APP_NAME-Setup.pkg"
  mkdir -p "$work/open" && rm -f "$out"
  (cd "$work/open" && xar -xf ../named.pkg && xar --distribution --compression=none -cf "$out" *)
  rm -rf "$work"
  echo "✓ $BUILD_DIR/$APP_NAME-Setup.pkg"
}

previews() {
  echo "→ Drawing previews"
  compile "$BUILD_DIR/render-previews" -- Sources/App/*.swift
  "$BUILD_DIR/render-previews" --render docs
}

icon() {
  echo "→ Drawing app icon"
  local set="$BUILD_DIR/AppIcon.iconset"
  rm -rf "$set" && mkdir -p "$set"
  compile "$BUILD_DIR/render-previews" -- Sources/App/*.swift
  "$BUILD_DIR/render-previews" --icon "$set"
  iconutil -c icns "$set" -o Resources/AppIcon.icns
  echo "✓ Resources/AppIcon.icns"
}

case "${1:-build}" in
  build) build ;;
  install) install_app ;;
  setup) setup ;;
  previews) previews ;;
  icon) icon ;;
  clean) rm -rf "$BUILD_DIR" ;;
  *) echo "usage: $0 [build|install|setup|previews|icon|clean]" >&2; exit 1 ;;
esac
