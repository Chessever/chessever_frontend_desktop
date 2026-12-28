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
WRANGLER=(npx --yes "wrangler@${WRANGLER_VERSION:-4}")
# The signed-out Likes and Events previews return 503 without these. The apex
# Worker is a separate deployment, so it needs its own copies of both secrets.
required_secrets=(SIGNIN_PREVIEW_SUPABASE_URL SIGNIN_PREVIEW_SUPABASE_SERVICE_ROLE)
missing_secrets() {
  local config="$1" list="$2" name
  for name in "${required_secrets[@]}"; do
    if ! printf '%s\n' "$list" | grep -Eq '"name"[[:space:]]*:[[:space:]]*"'"$name"'"'; then
      echo "$config is missing Worker secret $name; signed-out Likes/Events previews return 503 without it." >&2
      return 1
    fi
  done
}
# The list can fail for a moment right after a deploy. An answer that never came
# says nothing about the secrets: on 2026-12-28 it stopped a deploy between the
# two Workers.
list_secrets() {
  local attempt
  for attempt in 1 2 3; do
    "${WRANGLER[@]}" secret list -c "$1" 2>/dev/null && return 0
    [[ $attempt == 3 ]] || sleep "${SECRET_LIST_WAIT:-5}"
  done
  echo "warning: could not list the secrets of $1; they were not checked." >&2
  return 1
}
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
  if secrets="$(list_secrets "$config")"; then
    missing_secrets "$config" "$secrets" || exit 1
  fi
  "${WRANGLER[@]}" deploy -c "$config" ${catalog[@]+"${catalog[@]}"} "$@"
  if secrets="$(list_secrets "$config")"; then
    missing_secrets "$config" "$secrets" || exit 1
  fi
done
