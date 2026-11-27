#!/usr/bin/env bash
# Checks an SBOM file and uploads it to Craken with a per-org CI token. Shared by every build system.
# Usage: upload.sh <sbom.json>
# Env: CRAKEN_TOKEN, CRAKEN_PRODUCT, CRAKEN_VERSION, SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY,
#      CRAKEN_UPLOAD (false = check only), GITHUB_OUTPUT (optional, gets release-id).
set -euo pipefail

sbom=$1
max_bytes=$((20 * 1024 * 1024))
fail() { echo "::error::$*"; exit 1; }

[ -f "$sbom" ] || fail "SBOM file not found: $sbom"
size=$(wc -c < "$sbom" | tr -d ' ')
[ "$size" -le "$max_bytes" ] || fail "SBOM is $((size / 1024 / 1024)) MB; the limit is 20 MB."
jq empty "$sbom" 2>/dev/null || fail "SBOM is not valid JSON: $sbom"
# Same checks as ingest_release, so a bad file fails here with no network call.
jq -e 'type == "object" and ((has("bomFormat") and has("specVersion")) or has("spdxVersion"))' "$sbom" >/dev/null \
  || fail "Not a CycloneDX or SPDX JSON SBOM: CycloneDX needs bomFormat + specVersion, SPDX needs spdxVersion."
echo "SBOM ok: $sbom ($size bytes)"

if [ "${CRAKEN_UPLOAD:-true}" = "false" ]; then
  echo "upload: false, skipping upload."
  exit 0
fi

for v in CRAKEN_TOKEN CRAKEN_PRODUCT CRAKEN_VERSION SUPABASE_URL SUPABASE_PUBLISHABLE_KEY; do
  [ -n "${!v:-}" ] || fail "$v is empty. Set the matching input of the Action."
done
[ -n "${GITHUB_ACTIONS:-}" ] && echo "::add-mask::$CRAKEN_TOKEN"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# The token is read from the environment, never put on a command line.
jq -n --slurpfile s "$sbom" \
  '{p_token: env.CRAKEN_TOKEN, p_product: env.CRAKEN_PRODUCT, p_version: env.CRAKEN_VERSION, p_sbom: $s[0]}' \
  > "$tmp/body.json"

status=$(curl -sS --retry 3 -o "$tmp/resp.json" -w '%{http_code}' -X POST "${SUPABASE_URL%/}/rest/v1/rpc/ingest_release_ci" \
  -H "apikey: $SUPABASE_PUBLISHABLE_KEY" -H "Content-Type: application/json" \
  --data-binary "@$tmp/body.json") || fail "Could not reach $SUPABASE_URL."

if [ "$status" -lt 300 ]; then
  release_id=$(jq -r . "$tmp/resp.json")
  echo "Uploaded: $CRAKEN_PRODUCT $CRAKEN_VERSION, release $release_id"
  [ -n "${GITHUB_OUTPUT:-}" ] && echo "release-id=$release_id" >> "$GITHUB_OUTPUT"
  exit 0
fi

code=$(jq -r '.code // empty' "$tmp/resp.json" 2>/dev/null || true)
message=$(jq -r '.message // empty' "$tmp/resp.json" 2>/dev/null || true)
if [ "$code" = "23505" ]; then
  # A rerun of the same tag must not fail the build. The RPC raises before returning, so no release-id here.
  echo "::notice::$message"
  exit 0
fi
fail "Upload failed (HTTP $status${code:+, $code}): ${message:-$(head -c 500 "$tmp/resp.json")}"
