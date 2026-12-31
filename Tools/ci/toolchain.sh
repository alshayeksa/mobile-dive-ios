#!/bin/bash
# Select and prove every tool the project asks for.
set -euo pipefail
[[ -d "$XCODE" ]] || { echo "::error::$XCODE is missing"; ls -d /Applications/Xcode*; exit 1; }
sudo xcode-select -s "$XCODE"
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version | grep '^27\.' || { echo '::error::No iOS 27 SDK'; exit 1; }
rustup toolchain install "$RUST" --profile minimal --no-self-update
rustup target add --toolchain "$RUST" aarch64-apple-ios
rustup default "$RUST"
rustc --version; cargo --version; python3 --version
command -v xcodegen >/dev/null || brew install --quiet xcodegen
xcodegen --version
xcrun metal --version >/dev/null 2>&1 || xcodebuild -downloadComponent MetalToolchain
