#!/usr/bin/env bash
# Publish the same release to the app subdomain and the apex router.
# WEB_DEPLOY_TARGET=app is available during rollback. The first route
# transfer is a separate operation (docs/web_build_feature_parity.md).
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
case "${WEB_DEPLOY_TARGET:-both}" in
  both) configs=(wrangler.web.jsonc wrangler.web.apex.jsonc) ;;
  app) configs=(wrangler.web.jsonc) ;;
  apex) configs=(wrangler.web.apex.jsonc) ;;
  *) echo "Unknown WEB_DEPLOY_TARGET" >&2; exit 1 ;;
esac
for config in "${configs[@]}"; do
  catalog=()
  if [[ "$config" == wrangler.web.apex.jsonc ]]; then
    # CI supplies the public browser settings. A manual redeploy without
    # them keeps the project's existing Worker variables.
    if [[ -n "${CATALOG_SUPABASE_URL:-}" && -n "${CATALOG_ANON_KEY:-}" ]]; then
      catalog=(--var "CATALOG_SUPABASE_URL:$CATALOG_SUPABASE_URL" --var "CATALOG_ANON_KEY:$CATALOG_ANON_KEY")
    else
      catalog=(--keep-vars)
    fi
  fi
  npx --yes "wrangler@${WRANGLER_VERSION:-4}" deploy -c "$config" "${catalog[@]}" "$@"
done
