#!/usr/bin/env bash
# Deploys build/web (from scripts/build_web.sh) to app.chessever.com as the
# Cloudflare Worker described in wrangler.web.jsonc. The custom domain route
# creates its DNS record and certificate on first deploy. The same deploy
# serves chessever.com/webapp/, which the chessever.com Worker forwards here.
#
# Needs a wrangler login (or CLOUDFLARE_API_TOKEN) that can deploy Workers on
# the account owning the chessever.com zone, named by CLOUDFLARE_ACCOUNT_ID.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"
: "${CLOUDFLARE_ACCOUNT_ID:?Set CLOUDFLARE_ACCOUNT_ID to the account that owns the chessever.com zone}"

# The build is content-hashed (main.dart.<hash>.wasm).
if ! compgen -G 'build/web/main.dart.*.wasm' > /dev/null; then
  echo "build/web has no Wasm build; run scripts/build_web.sh first." >&2
  exit 1
fi
oversized="$(find build/web -type f -size +25M -not -path 'build/web/assets/assets/engine/*')"
if [[ -n "$oversized" ]]; then
  echo "Workers assets must be 25 MiB or smaller:" >&2
  echo "$oversized" >&2
  exit 1
fi

# CI pins an exact release (WRANGLER_VERSION) because the deploy token sits in
# this process's environment; a hand-run deploy takes the newest wrangler 4.
npx --yes "wrangler@${WRANGLER_VERSION:-4}" deploy -c wrangler.web.jsonc "$@"
