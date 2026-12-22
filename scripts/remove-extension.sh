#!/usr/bin/env bash
# Unload + delete a loaded agent by its manifest id.
# Usage: ./scripts/remove-extension.sh [--confirm-soft] com.duplocloud.helloworld
#   --confirm-soft  remove it even though other installed agents soft-depend on it (they keep running, with reduced
#                   features). An agent that other installed agents hard-depend on can't be removed until they are.
set -euo pipefail
cd "$(dirname "$0")/.."

QUERY=""
if [ "${1:-}" = "--confirm-soft" ]; then QUERY="?confirm=soft"; shift; fi
ID="${1:?usage: remove-extension.sh [--confirm-soft] <extension-id>}"
source "$(dirname "$0")/_target.sh"   # → BASE_URL + TOKEN from .env per DUPLO_TARGET
[ -n "$TOKEN" ] || { echo "No token resolved — set DUPLO_ADMIN_TOKEN (local) or DUPLO_TOKEN (remote) in .env." >&2; exit 1; }
agent_routes_init                     # → AGENT_API_ADMIN: admin/agents, or admin/extensions on an older platform

echo "==> Removing agent '$ID' from $BASE_URL"
BODY="$(mktemp)"; trap 'rm -f "$BODY"' EXIT
STATUS="$(curl -sS -o "$BODY" -w '%{http_code}' -X DELETE "$BASE_URL/v1/aiservicedesk/$AGENT_API_ADMIN/$ID$QUERY" \
  -H "Authorization: Bearer $TOKEN")"
case "$STATUS" in
  2??) echo "==> Removed (route withdrawn live)." ;;
  409)
    cat "$BODY" >&2; echo >&2
    if grep -q '"soft_dependents_confirm"' "$BODY"; then
      echo "Other installed agents soft-depend on '$ID' (listed above). Re-run with --confirm-soft to remove it anyway." >&2
    else
      echo "Other installed agents need '$ID' (listed above). Remove them first." >&2
    fi
    exit 1 ;;
  *) echo "Remove failed: HTTP $STATUS" >&2; cat "$BODY" >&2; echo >&2; exit 1 ;;
esac
