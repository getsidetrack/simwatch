#!/bin/bash
# Package an already built, signed .app. Setting INSTALLER_IDENTITY signs and submits the PKG to Apple.
set -euo pipefail
app="${1:?path to Simwatch.app}"
out="${2:?output directory}"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
build=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]{4}\.[0-9]+$ ]]
codesign --verify --strict --deep "$app"
mkdir -p "$out"
name="Simwatch-$version"
args=()
if [[ -n "${INSTALLER_IDENTITY:-}" ]]; then
  args=(--sign "$INSTALLER_IDENTITY" --timestamp)
fi
pkgbuild --component "$app" --install-location /Applications --identifier app.sidetrack.Simwatch.pkg \
  --version "$build" ${args[@]+"${args[@]}"} "$out/$name.pkg"
if [[ -n "${INSTALLER_IDENTITY:-}" ]]; then
  pkgutil --check-signature "$out/$name.pkg"
  bash "$(dirname "$0")/asc.sh" notarization submit --file "$out/$name.pkg" --wait
  # Stapling a flat package may replace the file. Validate the resulting path separately.
  xcrun stapler staple "$out/$name.pkg"
  bash "$(dirname "$0")/asc.sh" notarization validate --file "$out/$name.pkg"
  pkgutil --check-signature "$out/$name.pkg"
  spctl -a -t install -vv "$out/$name.pkg"
fi
ditto -c -k --keepParent "$app" "$out/$name.zip"
(cd "$out" && shasum -a 256 "$name.pkg" "$name.zip" > SHA256SUMS)
