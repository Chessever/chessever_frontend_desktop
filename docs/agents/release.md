# Desktop release names and retention

Procedure: `docs/ci/github-actions-release.md`. Desktop CI runs on GitHub Actions and `codemagic.yaml` is kept as the behavior reference, so run `ruby scripts/ci/check_codemagic_parity.rb` when changing either. Publishing to R2 is an explicit manual choice.

## Apple Silicon names are frozen; Intel is additive

Installed Silicon clients poll the updater with `platform: macos` and the website Mac link resolves `Chessever.dmg`; renaming either strands every installed client and breaks the download link.

- Silicon: updater key / archive slug / `ingest` arg `macos`, stable `Chessever.dmg`, versioned `Chessever-<version>.dmg`.
- Intel: `macos-x64`, `Chessever-intel.dmg`, `Chessever-<version>-intel.dmg`.
- The branch lives in `scripts/codemagic_publish_macos.sh`; leave the Silicon side alone and do not make the two branches symmetric.
- New macOS variants get new names beside these; never rename or repoint existing ones, and link Silicon downloads to `Chessever.dmg`, never `Chessever-arm64.dmg`.

## Compensations for stranded builds 264/265

Builds 264 and 265 shipped with the Silicon key `macos-arm64`, so their version check matches nothing. Do not remove these two compensations until those installs have drained:

- The release service on the release server mirrors every `macos` ingest to an additive `macos-arm64` item (`_mirror_macos_arm64`; `CHESSEVER_UPDATES_MACOS_ARM64_MIRROR=0` disables it). One update through it heals a client permanently.
- `downloads/Chessever-arm64.dmg` holds the current Silicon installer, because those builds hardcode that URL as their manual fallback; `scripts/r2_publish_release.py` writes it on every `macos` publish.

## One release per platform

`KEEP_LAST_N=1` (`scripts/codemagic_publish_wrapper.sh`, legacy release server) and `KEEP_RELEASES_PER_PLATFORM=1` (`scripts/r2_publish_release.py`) keep one archive per platform. Do not raise either: the updater always targets the highest `shortVersion` and rollback is a new forward build, so older archives are never fetched, and at about 1.3 GB per platform per release they fill the disk.
