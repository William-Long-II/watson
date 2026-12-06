#!/bin/sh
# Signs the built Mac app with a Developer ID certificate, has Apple
# notarise it, and staples the ticket, so macOS opens it from a
# download without being told to. Run on a Mac after
# `flutter build macos --release`, with in the environment:
#
#   MACOS_CERTIFICATE           the certificate and its key, a .p12 in base64
#   MACOS_CERTIFICATE_PASSWORD  what the .p12 is locked with
#   NOTARY_KEY                  an App Store Connect API key, the text of its .p8
#   NOTARY_KEY_ID               that key's ID
#   NOTARY_ISSUER_ID            the issuer the key belongs to
set -eu
cd "$(dirname "$0")/.."

app=build/macos/Build/Products/Release/watson.app
[ -d "$app" ] || { echo "Build first: flutter build macos --release" >&2; exit 1; }

work=$(mktemp -d)
keychain="$work/signing.keychain-db"
before=$(security list-keychains -d user | tr -d '"')
# shellcheck disable=SC2086
trap 'security list-keychains -d user -s $before; security delete-keychain "$keychain" 2>/dev/null || true; rm -rf "$work"' EXIT

# A keychain of its own, gone when this ends.
lock=$(uuidgen)
security create-keychain -p "$lock" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$lock" "$keychain"
printf '%s' "$MACOS_CERTIFICATE" | base64 --decode > "$work/certificate.p12"
security import "$work/certificate.p12" -k "$keychain" \
  -P "$MACOS_CERTIFICATE_PASSWORD" -T /usr/bin/codesign >/dev/null
# The authority between Apple's root and the certificate.
curl -fsS -o "$work/authority.cer" \
  https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer
security import "$work/authority.cer" -k "$keychain" >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$lock" "$keychain" >/dev/null
# shellcheck disable=SC2086
security list-keychains -d user -s "$keychain" $before

identity=$(security find-identity -v -p codesigning "$keychain" \
  | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
[ -n "$identity" ] || { echo "The certificate is not a Developer ID Application one" >&2; exit 1; }

sign() {
  codesign --force --options runtime --timestamp \
    --keychain "$keychain" --sign "$identity" "$@"
}

# From the inside out: what the app holds, then the app.
find "$app/Contents/Frameworks" -depth \
  \( -name '*.dylib' -o -name '*.framework' \) | while IFS= read -r inside; do
  sign "$inside"
done
sign --entitlements macos/Runner/Release.entitlements "$app"
codesign --verify --deep --strict "$app"

ditto -c -k --keepParent "$app" "$work/watson.zip"
printf '%s' "$NOTARY_KEY" > "$work/key.p8"
xcrun notarytool submit "$work/watson.zip" --wait --output-format json \
  --key "$work/key.p8" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" \
  > "$work/answer.json" || true
cat "$work/answer.json"
echo
if ! grep -q '"status" *: *"Accepted"' "$work/answer.json"; then
  id=$(sed -n 's/.*"id" *: *"\([^"]*\)".*/\1/p' "$work/answer.json" | head -1)
  [ -z "$id" ] || xcrun notarytool log "$id" \
    --key "$work/key.p8" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" || true
  echo "Apple did not notarise the app" >&2
  exit 1
fi

xcrun stapler staple "$app"
# As macOS will judge it when it is opened from a download.
spctl --assess --type execute --verbose=2 "$app"
echo "Signed and notarised: $identity"
