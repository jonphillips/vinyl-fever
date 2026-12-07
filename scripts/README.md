# Legacy scripts

## Installing Vinyl Fever

[`install-vinyl-fever`](install-vinyl-fever) builds, verifies, and installs the Mac app. Use
`--yes` to confirm quitting a running app from a non-interactive terminal or SSH session; without
it, the installer asks on an interactive terminal.

These Python and shell tools are the current music-library workflow engines and
serve as **evidence**, not as the product interface. The plan (see
[../docs/technical-architecture.md](../docs/technical-architecture.md), Script
Reassessment) is to reimplement stable workflow logic in Swift and keep only the
audio-tool orchestration (ffmpeg / metaflac / mutagen) as subprocesses.

Do not assume `--dry-run` means no writes; verify per script (for example
`prep_release.sh` still writes checksum/fingerprint output in dry-run).

## Layout

- `shell/` — `music_pipeline.sh` (the canonical live-show prep engine) and
  `prep_release.sh`.
- `python/` — batch conversion, tag scrubbing, dedup, triage, and compilation
  helpers. Tests in `python/tests/`.

## Mac setup

[`setup-mac`](setup-mac) checks the Build, Chat, and Poll roles against
[`docs/setup/README.md`](../docs/setup/README.md). It reports first by default;
pass `--apply` to install or restore the steps the script can automate. Shared,
non-secret machine constants live in [`machine.conf`](machine.conf).

The Xcode project is generated from `project.yml` and is not committed. After cloning, enable
the checkout hook with `git config core.hooksPath .githooks` and run `xcodegen generate` once.

## Setup

```sh
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
python -m pytest python/tests
```
