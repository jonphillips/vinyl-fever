#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
cd "$fixture"
git init -q
git config user.name Fixture
git config user.email fixture@example.com
mkdir -p scripts VinylFeverNotes/Sources VinylFeverAppleMusic/Sources VinylFeverMobile VinylFeverCore/Sources/VinylFeverCore/Playlists
cp "$root/scripts/verify" scripts/
echo base > base
echo tracked > VinylFeverNotes/Sources/example.swift
git add .
git commit -qm base
git update-ref refs/remotes/origin/main HEAD
check() {
  actual="$(scripts/verify "$@")"
  if [[ "$actual" != "$expected" ]]; then printf 'expected:\n%s\nactual:\n%s\n' "$expected" "$actual" >&2; exit 1; fi
}
drift='scripts/check-drift.sh'
notes='swift test --package-path VinylFeverNotes'
listening='swift test --package-path VinylFeverListening'
apple='swift test --package-path VinylFeverAppleMusic'
core='swift test --package-path VinylFeverCore'
mac='xcodebuild -scheme VinylFever -destination platform=macOS -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile test'
ios='xcodebuild -scheme VinylFeverMobile -destination platform=iOS Simulator,name=iPhone 18 Pro -skipMacroValidation -onlyUsePackageVersionsFromResolvedFile test'
perf='scripts/perf-tests'
echo docs > notes.md
expected="$drift"; check --list
echo source > VinylFeverNotes/Sources/example.swift
expected="$(printf '%s\n' "$drift" "$notes" "$listening" "$apple" "$core" "$mac" "$ios")"; check --list
git checkout -- VinylFeverNotes/Sources/example.swift
echo source > VinylFeverAppleMusic/Sources/example.swift
expected="$(printf '%s\n' "$drift" "$apple" "$core" "$mac" "$ios")"; check --list
rm VinylFeverAppleMusic/Sources/example.swift
echo source > VinylFeverMobile/example.swift
expected="$(printf '%s\n' "$drift" "$ios")"; check --list
rm VinylFeverMobile/example.swift
mkdir -p VinylFeverNotes/Sources/VinylFeverNotes
echo source > VinylFeverNotes/Sources/VinylFeverNotes/PlaylistProgress.swift
expected="$(printf '%s\n' "$drift" "$notes" "$listening" "$apple" "$core" "$mac" "$ios" "$perf")"; check --list
rm VinylFeverNotes/Sources/VinylFeverNotes/PlaylistProgress.swift
echo source > VinylFeverCore/Sources/VinylFeverCore/Playlists/LibraryIndex.swift
expected="$(printf '%s\n' "$drift" "$core" "$mac" "$ios" "$perf")"; check --list
expected="$(printf '%s\n' "$drift" "$notes" "$listening" "$apple" "$core" "$mac" "$ios" "$perf")"
git update-ref -d refs/remotes/origin/main
check --full --list
if scripts/verify --list missing-base >/dev/null 2>&1; then echo 'invalid base accepted' >&2; exit 1; fi
git update-ref refs/remotes/origin/main HEAD
rm VinylFeverCore/Sources/VinylFeverCore/Playlists/LibraryIndex.swift
echo source > 'VinylFeverMobile/Playlist "Up Next".swift'
mkdir -p assets
for ((i=0; i<4000; i++)); do : > "assets/$i"; done
expected="$(printf '%s\n' "$drift" "$ios")"; check --list
echo 'verify fixtures passed'
