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
  for name in APPLE_TEAM_ID ARTIFACT_PASSWORD KEYCHAIN_PASSWORD CERTIFICATE CERTIFICATE_PASSWORD PROFILE_APP PROFILE_ROUTE PROFILE_CONTROLS; do
    [[ -n "${!name}" ]] || { echo "::error::Signing secret for $name is not set for mode $MODE"; missing=1; }
  done
  exit $missing ;;
import)
  umask 077
  mkdir -p build/signing "$profiles"
  printf '%s' "$CERTIFICATE" | base64 -D > build/signing/certificate.p12
  security create-keychain -p "$KEYCHAIN_PASSWORD" "$keychain"
  security set-keychain-settings -lut 7200 "$keychain"
  security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$keychain"
  security import build/signing/certificate.p12 -k "$keychain" -P "$CERTIFICATE_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$keychain" >/dev/null
  security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
  identities=$(security find-identity -v -p codesigning "$keychain")
  case "$MODE" in development) identity='Apple Development';; *) identity='Apple Distribution';; esac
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
