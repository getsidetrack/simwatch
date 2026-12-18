#!/bin/bash
# Use only on a disposable copy of the release build with a trusted keychain.
set -euo pipefail
app="${1:?path to Simwatch.app}"
out="${2:?output directory}"
team=FJ8D4G44S8
[[ "${APPLICATION_IDENTITY:-}" == "Developer ID Application: "*" ($team)" ]] || {
  echo "Expected a Developer ID Application identity for $team" >&2
  exit 1
}
[[ "${INSTALLER_IDENTITY:-}" == "Developer ID Installer: "*" ($team)" ]] || {
  echo "Expected a Developer ID Installer identity for $team" >&2
  exit 1
}
command -v asc >/dev/null
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]{4}\.[0-9]+$ ]]
work=$(mktemp -d)
trap 'rm -f "$work/submit.zip"; rmdir "$work"' EXIT
codesign --force --options runtime --timestamp --sign "$APPLICATION_IDENTITY" "$app"
codesign --verify --strict --deep '-R=anchor apple generic and identifier "app.sidetrack.Simwatch" and certificate leaf[subject.OU] = "FJ8D4G44S8"' "$app"
ditto -c -k --keepParent "$app" "$work/submit.zip"
bash "$(dirname "$0")/asc.sh" notarization submit --file "$work/submit.zip" --wait
bash "$(dirname "$0")/asc.sh" notarization staple --file "$app" --confirm
spctl -a -t execute -vv "$app"
bash "$(dirname "$0")/package.sh" "$app" "$out"
