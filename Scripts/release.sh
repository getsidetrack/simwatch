#!/bin/bash
# Build and verify locally. Publication requires an explicit flag.
set -euo pipefail
cd "$(dirname "$0")/.."
channel=${1:-}
publish=${2:-}
[[ "$channel" == test || "$channel" == stable ]] && [[ $# -le 2 && ( -z "$publish" || "$publish" == --publish ) ]] || {
  echo 'Usage: bash Scripts/release.sh test|stable [--publish]' >&2
  exit 2
}
repo=getsidetrack/simwatch
commit=$(git rev-parse HEAD)
check_source() {
  [[ -z "$(git status --porcelain)" && "$(git rev-parse HEAD)" == "$commit" &&
     "$(gh api "repos/$repo/commits/main" --jq .sha)" == "$commit" ]] || {
    echo 'Publish from a clean checkout matching GitHub main.' >&2
    exit 1
  }
}
if [[ -n "$publish" ]]; then check_source; fi
mkdir -p build
work=$(mktemp -d "$PWD/build/run.XXXXXXXX")
out="$work/release"
app="$work/Simwatch.app"
bash Scripts/test-claims.sh
if command -v bitrig >/dev/null; then
  bitrig build -destination 'generic/platform=macOS' -configuration Release > "$work/build.json"
  product=$(plutil -extract builds.0.apps.0 raw "$work/build.json")
else
  xcslot xcodebuild --products-to "$work/products" -scheme Simwatch -configuration Release -destination 'generic/platform=macOS' build
  product=$(find "$work/products" -type d -name Simwatch.app -print -quit)
fi
ditto "$product" "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]{4}\.[1-9][0-9]*$ ]]
name=Simwatch-$version
if [[ -n "$publish" ]]; then
  gh api "repos/$repo/git/matching-refs/tags/v$version" --jq '.[].ref' > "$work/tags"
  if grep -Fxq "refs/tags/v$version" "$work/tags"; then
    echo "v$version already exists. Increment MARKETING_VERSION." >&2
    exit 1
  fi
fi
codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" "$work/adhoc.zip"
if [[ "$channel" == test ]]; then
  unset INSTALLER_IDENTITY
  codesign --force --sign "${TEST_IDENTITY:?Set TEST_IDENTITY to your Apple Development fingerprint}" "$app"
  bash Scripts/package.sh "$app" "$out"
  flags=(--prerelease --notes "Apple Development test build. The installer is unsigned. Neither download is notarized. Gatekeeper may block installation. Enable Include signed test releases to update.")
else
  bash Scripts/sign-release.sh "$app" "$out"
  flags=(--generate-notes)
fi
codesign --verify --strict --deep '-R=anchor apple generic and identifier "app.sidetrack.Simwatch" and certificate leaf[subject.OU] = "FJ8D4G44S8"' "$app"
(cd "$out" && shasum -a 256 -c SHA256SUMS && unzip -tq "$name.zip" &&
  pkgutil --payload-files "$name.pkg" | grep 'Simwatch.app/Contents/MacOS/Simwatch$')
export TEST_RUNNER_SIMWATCH_SIGNED_ZIP="$out/$name.zip"
export TEST_RUNNER_SIMWATCH_ADHOC_ZIP="$work/adhoc.zip"
export TEST_RUNNER_SIMWATCH_VERSION="$version"
if command -v bitrig >/dev/null; then
  bitrig test -scheme Simwatch
else
  xcslot xcodebuild -scheme Simwatch -destination 'platform=macOS' test
fi
echo "Verified $channel artifacts in $out"
if [[ -n "$publish" ]]; then
  check_source
  gh release create "v$version" --repo "$repo" --target "$commit" --title "Simwatch $version" \
    "${flags[@]}" "$out/$name.zip" "$out/$name.pkg" "$out/SHA256SUMS"
fi
