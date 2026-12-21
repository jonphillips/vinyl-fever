#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
quiet_run="${JON_PLATFORM:-$HOME/code/jon-platform}/scripts/quiet-run"
xcodegen generate
"$quiet_run" xcodebuild -scheme VinylFever -destination 'platform=macOS' -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build-for-testing
"$quiet_run" xcodebuild -scheme VinylFeverMobile -destination 'generic/platform=iOS Simulator' -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile build-for-testing
"$quiet_run" xcodebuild -scheme 'VF Listening Poller' -destination 'platform=macOS' -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO build
"${JON_PLATFORM:-$HOME/code/jon-platform}/scripts/check-handoff" || true
