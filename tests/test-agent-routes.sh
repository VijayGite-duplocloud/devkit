#!/usr/bin/env bash
# Checks agent_routes_init in scripts/_target.sh: which route names the scripts use against a given platform.
#
# The platform serves each agent endpoint under its agent name (admin/agents, agent-studio, ...) and under the
# original "extension" name. A platform that predates the agent names serves only the original ones. The probe may
# choose the agent names only when GET agent-studio/sdk-version demonstrably exists; every other outcome must fall
# back to the original names, which every platform serves. A stub `curl` stands in for the platform.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
PASS=0; FAIL=0
t()   { printf '  %s … ' "$1"; }
ok()  { echo "ok"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"

# The stub prints "$BODY" then "\n$CODE" (what `curl -w '\n%{http_code}'` prints), or exits $RC with no output.
cat > "$TMP/bin/curl" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
[ -z "${STUB_RC:-}" ] || exit "$STUB_RC"
printf '%s\n%s' "${STUB_BODY:-}" "${STUB_CODE:-200}"
SH
chmod +x "$TMP/bin/curl"

AGENT="admin/agents admin/agent-registry agent-studio"
LEGACY="admin/extensions admin/extension-registry extensions"

# probe CODE BODY [RC] [VAR=value…] -> the three route names agent_routes_init picks (stdout), calls logged in $LOG.
LOG="$TMP/curl.log"
probe() {
  local code="$1" body="$2" rc="${3:-}"; shift 3 2>/dev/null || shift $#
  : > "$LOG"
  env -u DUPLO_TARGET -u DUPLO_HOST -u DUPLO_TOKEN -u DUPLO_AGENT_ROUTES PATH="$TMP/bin:$PATH" STUB_LOG="$LOG" \
    STUB_CODE="$code" STUB_BODY="$body" STUB_RC="$rc" DUPLO_BASE=http://platform.test/ DUPLO_ADMIN_TOKEN=tok \
    DUPLO_ENV_FILE=/dev/null "$@" \
    bash -c 'source scripts/_target.sh; agent_routes_init; echo "$AGENT_API_ADMIN $AGENT_API_REGISTRY $AGENT_API_PUBLIC"'
}

echo "agent_routes_init:"

t "a platform that serves agent-studio/sdk-version (200 + JSON) gets the agent names"
[ "$(probe 200 '{"version":"1.4.0"}')" = "$AGENT" ] && ok || bad "$(probe 200 '{"version":"1.4.0"}')"

t "the probe sends the token and asks for agent-studio/sdk-version, without a double slash"
probe 200 '{"version":"1.4.0"}' >/dev/null
if grep -q 'Authorization: Bearer tok' "$LOG" && grep -q 'http://platform.test/v1/aiservicedesk/agent-studio/sdk-version' "$LOG" \
   && [ "$(wc -l < "$LOG")" = 1 ]; then ok; else bad "$(cat "$LOG")"; fi

t "401 (the route exists, the token is not accepted) gets the agent names"
[ "$(probe 401 '')" = "$AGENT" ] && ok || bad "$(probe 401 '')"

t "403 gets the agent names"
[ "$(probe 403 '')" = "$AGENT" ] && ok || bad "$(probe 403 '')"

t "404 (a platform that predates the agent names) gets the original names"
[ "$(probe 404 '')" = "$LEGACY" ] && ok || bad "$(probe 404 '')"

t "a 200 that is a proxy's catch-all page, not the sdk-version JSON, gets the original names"
[ "$(probe 200 '<html><body>portal</body></html>')" = "$LEGACY" ] && ok || bad "$(probe 200 '<html></html>')"

t "a 500 gets the original names"
[ "$(probe 500 'boom')" = "$LEGACY" ] && ok || bad "$(probe 500 'boom')"

t "a 400 gets the original names"
[ "$(probe 400 '')" = "$LEGACY" ] && ok || bad "$(probe 400 '')"

t "an unreachable platform (curl fails, no output) gets the original names"
[ "$(probe 000 '' 7)" = "$LEGACY" ] && ok || bad "$(probe 000 '' 7)"

t "DUPLO_AGENT_ROUTES=agent skips the probe"
out="$(probe 404 '' '' DUPLO_AGENT_ROUTES=agent)"
if [ "$out" = "$AGENT" ] && [ ! -s "$LOG" ]; then ok; else bad "$out log=$(cat "$LOG")"; fi

t "DUPLO_AGENT_ROUTES=legacy skips the probe"
out="$(probe 200 '{"version":"1"}' '' DUPLO_AGENT_ROUTES=legacy)"
if [ "$out" = "$LEGACY" ] && [ ! -s "$LOG" ]; then ok; else bad "$out log=$(cat "$LOG")"; fi

t "an unrecognised DUPLO_AGENT_ROUTES is ignored and the platform is probed"
out="$(probe 404 '' '' DUPLO_AGENT_ROUTES=bogus)"
if [ "$out" = "$LEGACY" ] && [ -s "$LOG" ]; then ok; else bad "$out log=$(cat "$LOG")"; fi

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
