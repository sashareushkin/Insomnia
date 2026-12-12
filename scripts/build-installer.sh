#!/bin/bash
# Wrap an already built Insomnia.app in a local macOS Installer package.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

if [[ $# != 4 || "$1" != --app || "$3" != --output || "$4" != *.pkg || -d "$4" ]]; then
  echo "Usage: $0 --app /path/to/Insomnia.app --output /path/to/Insomnia.pkg" >&2
  exit 2
fi

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTPUT="$4"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/insomnia-installer.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

mkdir "$WORK/scripts"
APP="$WORK/scripts/Insomnia.app"
ditto "$2" "$APP"
codesign --verify --strict --deep "$APP"
INFO="$APP/Contents/Info.plist"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$INFO")"
if [[ "$(plutil -extract CFBundleIdentifier raw "$INFO")" != com.kgarg.insomnia ||
      ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ||
      "$(lipo -archs "$APP/Contents/MacOS/Insomnia")" != arm64 ||
      ! -x "$APP/Contents/Resources/backstop.sh" ]]; then
  echo "Expected a signed Apple Silicon Insomnia build with the sealed recovery script." >&2
  exit 1
fi
CDHASH="$(codesign -d --verbose=4 "$APP" 2>&1 | sed -n 's/^CDHash=//p')"
[[ "$CDHASH" =~ ^[0-9a-f]{40}$ ]] || { echo "Cannot read the app's code hash." >&2; exit 1; }
printf '%s\n' "$CDHASH" > "$WORK/scripts/Insomnia.cdhash"

install -m 755 "$SCRIPTS/install.sh" "$WORK/scripts/install.sh"
install -m 755 "$SCRIPTS/installer/postinstall" "$WORK/scripts/postinstall"
cp "$SCRIPTS/../LICENSE" "$WORK/scripts/LICENSE"
ditto "$SCRIPTS/installer/resources" "$WORK/resources"

# Keep the bundle with the scripts. A normal payload would replace the app
# before install.sh has checked the journal and unloaded the previous agent.
pkgbuild --nopayload --scripts "$WORK/scripts" \
  --identifier io.github.sashareushkin.insomnia.install --version "$VERSION" \
  "$WORK/install.pkg"
productbuild --distribution "$SCRIPTS/installer/Distribution.xml" \
  --package-path "$WORK" --resources "$WORK/resources" "$WORK/Insomnia.pkg"

mkdir -p "$(dirname "$OUTPUT")"
mv -f "$WORK/Insomnia.pkg" "$OUTPUT"
printf '%s\n' "$OUTPUT"
