#!/bin/bash
# resolve | archive | export | package. Runs on a fresh runner.
set -euo pipefail
cd "$(dirname "$0")/../.."
src=build/TestFlight/src
project="$src/MobileDive.xcodeproj"
out="$PWD/build/out"; spm="$PWD/build/spm"
mkdir -p "$out"
common=(-project "$project" -scheme MobileDive -clonedSourcePackagesDirPath "$spm" -skipMacroValidation)
pins="$project/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
# The log is public: hide the certificate holder, device IDs and hashes.
redact() { sed -E 's/(Apple (Distribution|Development)): [^")]*(\([A-Z0-9]+\))?/\1: [hidden]/g; s/[0-9A-F]{8}-[0-9A-F]{16}/[device]/g; s/[0-9A-Fa-f]{40}/[hash]/g'; }
run() { # log-name command...
  local log="$out/$1.log"; shift
  if ! "$@" >"$log" 2>&1; then
    grep -E '(error|fatal):|\*\* .* FAILED|errSec' "$log" | sort -u | head -60 | redact || true
    echo '--- end of log ---'; tail -40 "$log" | redact; return 1
  fi
}
case "$1" in
resolve)
  if [[ -f iOS/Package.resolved ]]; then
    mkdir -p "$(dirname "$pins")"; cp iOS/Package.resolved "$pins"
    run resolve xcodebuild -resolvePackageDependencies "${common[@]}" -onlyUsePackageVersionsFromResolvedFile
    cmp iOS/Package.resolved "$pins"
  else
    echo '::warning::iOS/Package.resolved is missing, so package versions are not pinned'
    run resolve xcodebuild -resolvePackageDependencies "${common[@]}"
  fi ;;
archive)
  sign=(CODE_SIGNING_ALLOWED=NO)
  if [[ "$MODE" != unsigned ]]; then
    # Written by signing.sh. Holds names and the team only, no secrets.
    source build/signing/settings.env
    sign=(CODE_SIGN_STYLE=Manual "DEVELOPMENT_TEAM=$TEAM" "CODE_SIGN_IDENTITY=$IDENTITY"
      "DIVE_PROFILE_APP=$NAME_APP" "DIVE_PROFILE_ROUTE=$NAME_ROUTE" "DIVE_PROFILE_CONTROLS=$NAME_CONTROLS"
      "OTHER_CODE_SIGN_FLAGS=--keychain $KEYCHAIN")
  fi
  run archive xcodebuild archive "${common[@]}" -configuration Release -destination generic/platform=iOS \
    -archivePath "$out/MobileDive.xcarchive" -derivedDataPath build/derived -disableAutomaticPackageResolution "${sign[@]}"
  tail -3 "$out/archive.log" ;;
export)
  source build/signing/settings.env
  case "$MODE" in development) method=debugging;; adhoc) method=release-testing;; testflight) method=app-store-connect;; esac
  python3 - "$method" "$TEAM" "$IDENTITY" "$NAME_APP" "$NAME_ROUTE" "$NAME_CONTROLS" <<'PY'
import plistlib,sys
method,team,identity,app,route,controls=sys.argv[1:]
b='ai.alshaye.mobiledive'
o=dict(method=method,teamID=team,signingStyle='manual',signingCertificate=identity,destination='export',
       stripSwiftSymbols=True,manageAppVersionAndBuildNumber=False,
       provisioningProfiles={b:app,b+'.route':route,b+'.Controls':controls})
if method!='app-store-connect': o['thinning']='<none>'
plistlib.dump(o,open('build/export.plist','wb'))
PY
  run export xcodebuild -exportArchive -archivePath "$out/MobileDive.xcarchive" -exportOptionsPlist build/export.plist -exportPath "$out/export"
  mv "$out"/export/*.ipa "$out/MobileDive.ipa" ;;
package)
  dist="$PWD/build/dist"; mkdir "$dist"
  ditto -c -k --keepParent "$out/MobileDive.xcarchive" "$dist/MobileDive.xcarchive.zip"
  if [[ -f "$out/MobileDive.ipa" ]]; then cp "$out/MobileDive.ipa" "$dist/"; fi
  cp "$pins" "$dist/Package.resolved"
  app="$out/MobileDive.xcarchive/Products/Applications/MobileDive.app"
  {
    echo "Mobile Dive build report"
    echo "Date (UTC):   $(date -u +%FT%TZ)"
    echo "Mode:         $MODE"
    echo "Commit:       $(git rev-parse HEAD)"
    echo "Run:          ${GITHUB_SERVER_URL:-}/${GITHUB_REPOSITORY:-}/actions/runs/${GITHUB_RUN_ID:-}"
    echo "Xcode:        $(xcodebuild -version | paste -sd' ' -)"
    echo "iOS SDK:      $(xcrun --sdk iphoneos --show-sdk-version)"
    echo "Rust:         $(rustc +"$RUST" --version)"
    echo "XcodeGen:     $(xcodegen --version)"
    echo "App version:  $(plutil -extract CFBundleShortVersionString raw "$app/Info.plist") ($(plutil -extract CFBundleVersion raw "$app/Info.plist"))"
    echo "WebRTC:       SHA-256 checked by Tools/prepare-media.sh"
    echo
    if [[ "$MODE" == unsigned ]]; then echo 'Signature:    NONE. This build cannot be installed on an iPhone.'
    else echo 'Signature:    verified (archive.py on the archive, verify.py on the IPA)'; fi
    cat build/verify.txt
  } | tee "$dist/BuildReport.txt"
  cd "$dist"
  files=(BuildReport.txt MobileDive.xcarchive.zip Package.resolved)
  if [[ -f MobileDive.ipa ]]; then files+=(MobileDive.ipa); fi
  shasum -a 256 "${files[@]}" | tee SHA256SUMS.txt
  if [[ "$MODE" != unsigned ]]; then
    : "${ARTIFACT_PASSWORD:?}"
    for name in MobileDive.ipa MobileDive.xcarchive.zip; do
      openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -md sha256 -salt -pass env:ARTIFACT_PASSWORD -in "$name" -out "$name.enc"
      rm "./$name"
    done
  fi
  { echo '```'; cat BuildReport.txt SHA256SUMS.txt; echo '```'; } >> "${GITHUB_STEP_SUMMARY:-/dev/null}" ;;
esac
