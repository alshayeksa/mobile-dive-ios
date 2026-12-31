#!/bin/bash
# check | import | clean. Never prints a secret, a device ID or profile contents.
# Everything secret stays under fixed names in build/signing, which is never uploaded.
set -euo pipefail
cd "$(dirname "$0")/../.."
keychain="$PWD/build/signing/mobiledive.keychain-db"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
case "$1" in
check)
  missing=0
  need=(APPLE_TEAM_ID ARTIFACT_PASSWORD ASC_KEY_ID ASC_ISSUER_ID ASC_KEY)
  if [[ "$MODE" == development ]]; then need=(APPLE_TEAM_ID ARTIFACT_PASSWORD KEYCHAIN_PASSWORD CERTIFICATE CERTIFICATE_PASSWORD PROFILE_APP PROFILE_ROUTE PROFILE_CONTROLS); fi
  for name in "${need[@]}"; do
    [[ -n "${!name}" ]] || { echo "::error::Signing secret for $name is not set for mode $MODE"; missing=1; }
  done
  exit $missing ;;
import)
  umask 077
  mkdir -p build/signing "$profiles"
  if [[ "$MODE" != development ]]; then
    printf '%s\n' "$ASC_KEY" > build/signing/AuthKey.p8
    openssl pkey -in build/signing/AuthKey.p8 -noout || { echo '::error::The API key is not a valid key'; exit 1; }
    { printf 'TEAM=%q\n' "$APPLE_TEAM_ID"; printf 'KEY_ID=%q\n' "$ASC_KEY_ID"; printf 'ISSUER=%q\n' "$ASC_ISSUER_ID"; } > build/signing/settings.env
    echo 'API key ready.'; exit 0
  fi
  printf '%s' "$CERTIFICATE" | base64 -D > build/signing/certificate.p12
  security create-keychain -p "$KEYCHAIN_PASSWORD" "$keychain"
  security set-keychain-settings -lut 7200 "$keychain"
  security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$keychain"
  security import build/signing/certificate.p12 -k "$keychain" -P "$CERTIFICATE_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$keychain" >/dev/null
  security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
  identities=$(security find-identity -v -p codesigning "$keychain")
  identity='Apple Development'
  grep -q "\"$identity" <<<"$identities" || { echo "::error::No valid $identity identity in the certificate"; exit 1; }
  { printf 'TEAM=%q\n' "$APPLE_TEAM_ID"; printf 'IDENTITY=%q\n' "$identity"; printf 'KEYCHAIN=%q\n' "$keychain"; } > build/signing/settings.env
  for slot in APP ROUTE CONTROLS; do
    value="PROFILE_$slot"
    printf '%s' "${!value}" | base64 -D > "build/signing/$slot.mobileprovision"
    security cms -D -i "build/signing/$slot.mobileprovision" > "build/signing/$slot.plist"
    uuid=$(plutil -extract UUID raw "build/signing/$slot.plist")
    name=$(plutil -extract Name raw "build/signing/$slot.plist")
    cp "build/signing/$slot.mobileprovision" "$profiles/MobileDive-$slot-$uuid.mobileprovision"
    printf 'NAME_%s=%q\n' "$slot" "$name" >> build/signing/settings.env
  done
  echo 'Signing material imported.' ;;
clean)
  security delete-keychain "$keychain" 2>/dev/null || true
  # Only files this script installed carry this prefix.
  find "$profiles" -maxdepth 1 -type f -name 'MobileDive-*.mobileprovision' -delete 2>/dev/null || true
  rm -rf ./build/signing
  echo 'Signing material removed.' ;;
esac
