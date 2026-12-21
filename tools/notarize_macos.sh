#!/bin/bash
set -euo pipefail

if [[ $# != 2 ]]; then
  echo 'Usage: bash tools/notarize_macos.sh INPUT.zip OUTPUT.zip' >&2
  exit 2
fi

input=$1
output=$2
: "${APPLE_SIGNING_CERTIFICATE:?Set the base64-encoded Developer ID certificate and private key}"
: "${APPLE_SIGNING_CERTIFICATE_PASSWORD:?Set the signing certificate export password}"
: "${APPLE_DEVELOPER_ID:?Set the Developer ID Application certificate name}"
: "${APPLE_NOTARY_KEY:?Set the base64-encoded App Store Connect team key}"
: "${APPLE_NOTARY_KEY_ID:?Set the App Store Connect key ID}"
: "${APPLE_NOTARY_ISSUER_ID:?Set the App Store Connect issuer ID}"

if [[ "$APPLE_DEVELOPER_ID" != "Developer ID Application: "* ]]; then
  echo 'APPLE_DEVELOPER_ID must name a Developer ID Application certificate.' >&2
  exit 2
fi

umask 077
scratch=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/nabhavani-notary.XXXXXX")
keychain="$scratch/signing.keychain-db"
trap 'security delete-keychain "$keychain" 2>/dev/null || true; rm -rf -- "$scratch"' EXIT

echo 'Importing the Developer ID certificate into a temporary keychain'
printf '%s' "$APPLE_SIGNING_CERTIFICATE" | base64 -D > "$scratch/certificate.p12"
printf '%s' "$APPLE_NOTARY_KEY" | base64 -D > "$scratch/notary.p8"
keychain_password=$(openssl rand -hex 32)
security create-keychain -p "$keychain_password" "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$scratch/certificate.p12" -k "$keychain" -f pkcs12 \
  -P "$APPLE_SIGNING_CERTIFICATE_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$keychain_password" "$keychain"

echo 'Signing the Mac app and bundled libraries'
ditto -x -k --norsrc "$input" "$scratch/app"
app="$scratch/app/nabhavani.app"
test -x "$app/Contents/MacOS/nabhavani"
sign=(codesign --force --timestamp --options runtime --keychain "$keychain" --sign "$APPLE_DEVELOPER_ID")

# Sign inside-out so the app signature records the final framework signatures.
find "$app/Contents/Frameworks" -depth \( -type d -name '*.framework' -o -type f -name '*.dylib' \) -print0 > "$scratch/signing-list"
while IFS= read -r -d '' component; do
  "${sign[@]}" "$component"
done < "$scratch/signing-list"
"${sign[@]}" --entitlements macos/Runner/Release.entitlements "$app"
codesign --verify --deep --strict --verbose=2 "$app"

echo 'Submitting the signed app to Apple and waiting for a decision'
ditto -c -k --keepParent "$app" "$scratch/submission.zip"
credentials=(--key "$scratch/notary.p8" --key-id "$APPLE_NOTARY_KEY_ID" --issuer "$APPLE_NOTARY_ISSUER_ID")
result="$scratch/notary-result.json"
submit_status=0
xcrun notarytool submit "$scratch/submission.zip" "${credentials[@]}" \
  --wait --timeout 25m --output-format json > "$result" || submit_status=$?
cat "$result"
status=$(plutil -extract status raw -o - "$result" 2>/dev/null || true)
if [[ $submit_status != 0 || "$status" != Accepted ]]; then
  submission=$(plutil -extract id raw -o - "$result" 2>/dev/null || true)
  if [[ -n "$submission" && "$status" == Invalid ]]; then
    xcrun notarytool log "$submission" "${credentials[@]}"
  fi
  echo 'Apple has not accepted this build. No notarized archive was produced.' >&2
  exit 1
fi

echo 'Stapling and validating the Apple ticket'
xcrun stapler staple "$app"
xcrun stapler validate "$app"
codesign --verify --deep --strict --verbose=2 "$app"
ditto -c -k --keepParent "$app" "$output"
