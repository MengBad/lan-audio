#!/usr/bin/env bash
set -euo pipefail
app="${1:?app bundle}"
version="${2:?expected version}"
arch="${3:?expected architecture}"
out="${4:?evidence path}"
case "$arch" in arm64|x86_64) ;; *) exit 2 ;; esac
test "$(uname -s)" = Darwin
test "$(uname -m)" = "$arch"
plist="$app/Contents/Info.plist"
plist_get() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist"; }
test "$(plist_get CFBundlePackageType)" = APPL
test "$(plist_get CFBundleShortVersionString)" = "$version"
main="$(plist_get CFBundleExecutable)"
case "$main" in ''|.*|*/*) exit 2 ;; esac
main="$app/Contents/MacOS/$main"
helper="$app/Contents/MacOS/lan-audio-macos-capture"
for binary in "$main" "$helper"; do
  test -f "$binary" && test -x "$binary" && test ! -L "$binary" || exit 1
  file -b "$binary" | grep -q '^Mach-O'
  test "$(lipo -archs "$binary")" = "$arch"
done
codesign --verify --deep --strict --verbose=2 "$app"
codesign --verify --strict --verbose=2 "$helper"
signature="$(codesign -dv --verbose=4 "$app" 2>&1)"
if grep -q '^Signature=adhoc$' <<< "$signature"; then
  signature_state=adhoc
elif grep -q '^Authority=Developer ID Application:' <<< "$signature" &&
     codesign --verify --strict -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$app"; then
  signature_state=developer-id
else
  signature_state=other
fi
notary_ticket=not-verified
if [[ "$signature_state" == developer-id ]] && xcrun stapler validate "$app"; then
  notary_ticket=stapled-ticket-verified
fi
gatekeeper=not-accepted-in-runner
if spctl --assess --type execute --verbose=4 "$app"; then
  gatekeeper=accepted-in-runner
fi
{
  source_sha="$(git rev-parse HEAD)"
  [[ "$source_sha" =~ ^[0-9a-f]{40}$ ]] || exit 1
  printf 'source_sha=%s\n' "$source_sha"
  printf 'version=%s\narchitecture=%s\nsignature=%s\nnotarization=%s\ngatekeeper=%s\n' \
    "$version" "$arch" "$signature_state" "$notary_ticket" "$gatekeeper"
  printf 'scope=bundle structure, native architecture, signature integrity only; no GUI/capture/playback test\n'
} > "$out"
cat "$out"
