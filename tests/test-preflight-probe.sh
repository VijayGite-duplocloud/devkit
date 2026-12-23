#!/usr/bin/env bash
# The preflight probe in .claude/commands/duplo-extension.md (Step 1): up() answers 200 when a platform serves
# sdk-version under agent-studio/ or, on an older platform, extensions/, and otherwise shows the status each name
# answered next to "down", so a bad token and a missing route read differently. The function is cut out of the command
# file and run with a stub curl, so nothing here touches the network. Usage: ./tests/test-preflight-probe.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
PASS=0; FAIL=0
t()   { printf '  %s … ' "$1"; }
ok()  { echo "ok"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
CMD=.claude/commands/duplo-extension.md

# From "up() {" to the first line that is just "}" (the command file may carry CRLF endings).
tr -d '\r' < "$CMD" | awk '/^up\(\) \{/{p=1} p{print} p&&/^\}$/{exit}' > "$TMP/up.sh"
t "the probe function is found in the command file"
if [ "$(wc -l < "$TMP/up.sh")" -gt 3 ] && grep -q '^}$' "$TMP/up.sh"; then ok; else bad "could not extract up() from $CMD"; fi

# A stub curl: prints the status for the requested route (env AGENT_CODE / LEGACY_CODE), as `-w %{http_code}` would.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/curl" <<'STUB'
#!/usr/bin/env bash
for a in "$@"; do url="$a"; done
case "$url" in
  */agent-studio/sdk-version) printf '%s' "${AGENT_CODE:-000}" ;;
  */extensions/sdk-version)   printf '%s' "${LEGACY_CODE:-000}" ;;
  *) printf '000' ;;
esac
[ "${CURL_RC:-0}" = 0 ] || exit "$CURL_RC"
STUB
chmod +x "$TMP/bin/curl"

probe() { # probe <agent code> <legacy code>; sets OUT and RC
  OUT="$(PATH="$TMP/bin:$PATH" AGENT_CODE="$1" LEGACY_CODE="$2" bash -c 'source "$1"; up http://x tok' _ "$TMP/up.sh")"; RC=$?
}

t "a platform with agent-studio answers 200"
probe 200 404
if [ "$RC" = 0 ] && [ "$OUT" = 200 ]; then ok; else bad "rc=$RC out=$OUT"; fi

t "an older platform (agent-studio 404, extensions 200) answers 200"
probe 404 200
if [ "$RC" = 0 ] && [ "$OUT" = 200 ]; then ok; else bad "rc=$RC out=$OUT"; fi

t "a bad token shows 401 for both names and fails"
probe 401 401
if [ "$RC" = 1 ] && grep -q "agent-studio=401" <<<"$OUT" && grep -q "extensions=401" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "a platform with neither route shows 404 (not the same as a bad token)"
probe 404 404
if [ "$RC" = 1 ] && grep -q "agent-studio=404" <<<"$OUT" && ! grep -q 401 <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "no connection shows 000"
probe 000 000
if [ "$RC" = 1 ] && grep -q "agent-studio=000" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "a catch-all 3xx or 5xx is not treated as up"
probe 302 503
if [ "$RC" = 1 ] && grep -q "agent-studio=302" <<<"$OUT" && grep -q "extensions=503" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

echo; echo "passed $PASS, failed $FAIL"; [ "$FAIL" = 0 ]
