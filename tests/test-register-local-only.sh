#!/usr/bin/env bash
# Checks that the register-* scripts only ever configure the local stack: they refuse a remote target without any
# network call, and run.sh pins the local target before it calls them.
#
# A stub `curl` first on PATH records every call, so nothing here reaches a real studio.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
PASS=0; FAIL=0
t()   { printf '  %s … ' "$1"; }
ok()  { echo "ok"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"
printf '#!/usr/bin/env bash\necho "$*" >> "%s/curl.log"\nexit 22\n' "$TMP" > "$TMP/bin/curl"
chmod +x "$TMP/bin/curl"

echo "register-* local-only guard:"

for s in agent persona llm qdrant; do
  t "register-$s.sh refuses DUPLO_TARGET=remote and makes no request"
  rm -f "$TMP/curl.log"
  OUT="$(env -u DUPLO_BASE -u DUPLO_ADMIN_TOKEN PATH="$TMP/bin:$PATH" DUPLO_ENV_FILE=/dev/null \
    DUPLO_TARGET=remote DUPLO_HOST=https://remote.example DUPLO_TOKEN=fixture \
    CLAUDE_MODEL=m "./scripts/register-$s.sh" 2>&1)"; RC=$?
  if [ "$RC" -ne 0 ] && grep -q 'local dev-kit stack only' <<<"$OUT" && [ ! -e "$TMP/curl.log" ]; then ok
  else bad "rc=$RC log=$([ -e "$TMP/curl.log" ] && echo present || echo none)"; fi
done

t "a host+token pair with no explicit target (in-platform ticket) is also refused"
OUT="$(env -u DUPLO_TARGET -u DUPLO_BASE PATH="$TMP/bin:$PATH" DUPLO_ENV_FILE=/dev/null \
  DUPLO_HOST=https://remote.example DUPLO_TOKEN=fixture ./scripts/register-agent.sh 2>&1)"; RC=$?
if [ "$RC" -ne 0 ] && grep -q "resolves to 'remote'" <<<"$OUT"; then ok; else bad "rc=$RC"; fi

t "a remote target set only in the env file is refused"
ENVF="$TMP/remote.env"; printf 'DUPLO_TARGET=remote\nDUPLO_HOST=https://remote.example\nDUPLO_TOKEN=fixture\n' > "$ENVF"
OUT="$(env -u DUPLO_TARGET -u DUPLO_HOST -u DUPLO_TOKEN -u DUPLO_BASE PATH="$TMP/bin:$PATH" DUPLO_ENV_FILE="$ENVF" \
  ./scripts/register-agent.sh 2>&1)"; RC=$?
if [ "$RC" -ne 0 ] && grep -q "resolves to 'remote'" <<<"$OUT" && [ ! -e "$TMP/curl.log" ]; then ok; else bad "rc=$RC"; fi

for s in agent persona llm qdrant; do
  for have in DUPLO_HOST=https://remote.example DUPLO_TOKEN=fixture; do
    miss="DUPLO_HOST"; [ "${have%%=*}" = DUPLO_HOST ] && miss="DUPLO_TOKEN"
    t "register-$s.sh with a remote target and no $miss reports local-only, not $miss"
    rm -f "$TMP/curl.log"
    OUT="$(env -u DUPLO_BASE -u DUPLO_ADMIN_TOKEN -u DUPLO_HOST -u DUPLO_TOKEN PATH="$TMP/bin:$PATH" \
      DUPLO_ENV_FILE=/dev/null DUPLO_TARGET=remote "$have" CLAUDE_MODEL=m "./scripts/register-$s.sh" 2>&1)"; RC=$?
    if [ "$RC" -ne 0 ] && grep -q 'local dev-kit stack only' <<<"$OUT" && ! grep -q 'is unset' <<<"$OUT" \
      && [ ! -e "$TMP/curl.log" ]; then ok
    else bad "rc=$RC out=$(head -1 <<<"$OUT")"; fi
  done
done

touch "$TMP/agent.zip"   # deploy-extension.sh checks its zip exists before it sources _target.sh
for s in build-extension deploy-extension remove-extension install-extensions; do
  t "$s.sh with a remote target and no DUPLO_HOST still reports the missing host"
  OUT="$(env -u DUPLO_BASE -u DUPLO_HOST PATH="$TMP/bin:$PATH" DUPLO_ENV_FILE=/dev/null \
    DUPLO_TARGET=remote DUPLO_TOKEN=fixture "./scripts/$s.sh" "$TMP/agent.zip" 2>&1)"; RC=$?
  if [ "$RC" -ne 0 ] && grep -q 'DUPLO_TARGET=remote but DUPLO_HOST is unset' <<<"$OUT" \
    && ! grep -q 'local dev-kit stack only' <<<"$OUT"; then ok
  else bad "rc=$RC out=$(head -1 <<<"$OUT")"; fi
done

t "run.sh failure hints tell the user to set DUPLO_TARGET=local"
if ! grep -E '(run|re-run) \./scripts/register-|: +\./scripts/register-' run.sh | grep -q .; then ok; else bad "hint without DUPLO_TARGET=local"; fi

t "run.sh pins DUPLO_TARGET=local and DUPLO_BASE before any register-* call"
# The pin must exist once, follow the API= line it reads, and precede every line that runs a register-* script.
# A "run" line is any non-comment line naming ./scripts/register-* that is not an echo (failure hints).
pin_check() { # $1 = file; prints the first problem, or nothing
  local f="$1" pins api runs n
  pins="$(grep -n '^export DUPLO_TARGET=local DUPLO_BASE=' "$f" | cut -d: -f1)"
  [ "$(grep -c . <<<"$pins")" = 1 ] && [ -n "$pins" ] \
    || { echo "expected exactly one 'export DUPLO_TARGET=local DUPLO_BASE=' line, found: ${pins:-none}"; return; }
  api="$(grep -nE '^[[:space:]]*API=' "$f" | head -1 | cut -d: -f1)"
  [ -n "$api" ] || { echo "no API= line"; return; }
  [ "$pins" -gt "$api" ] || { echo "pin (line $pins) precedes API= (line $api)"; return; }
  runs="$(grep -nE '\./scripts/register-' "$f" | grep -vE '^[0-9]+:[[:space:]]*#' | grep -vE '^[0-9]+:[[:space:]]*echo ')"
  [ -n "$runs" ] || { echo "no register-* call found"; return; }
  while IFS= read -r n; do
    [ "${n%%:*}" -gt "$pins" ] || { echo "register-* call before the pin (line $pins): line $n"; return; }
  done <<<"$runs"
}
PROBLEM="$(pin_check run.sh)"
if [ -z "$PROBLEM" ]; then ok; else bad "$PROBLEM"; fi

# The check itself must catch a misplaced call, a duplicated pin and a pin above API=.
t "the pin check rejects a register-* call above the pin, a second pin and a pin above API="
FX="$TMP/run.fixture"
printf 'API=x\n./scripts/register-agent.sh\nexport DUPLO_TARGET=local DUPLO_BASE="$API"\n' > "$FX"
P1="$(pin_check "$FX")"
printf 'API=x\nexport DUPLO_TARGET=local DUPLO_BASE="$API"\nexport DUPLO_TARGET=local DUPLO_BASE="$API"\n' > "$FX"
P2="$(pin_check "$FX")"
printf 'export DUPLO_TARGET=local DUPLO_BASE="$API"\nAPI=x\n./scripts/register-agent.sh\n' > "$FX"
P3="$(pin_check "$FX")"
printf 'API=x\n# ./scripts/register-x.sh\n  echo "run ./scripts/register-x.sh"\nexport DUPLO_TARGET=local DUPLO_BASE="$API"\nif ./scripts/register-llm.sh; then :; fi\n' > "$FX"
P4="$(pin_check "$FX")"
if grep -q 'line 2:' <<<"$P1" && grep -q 'exactly one' <<<"$P2" && grep -q 'precedes API=' <<<"$P3" && [ -z "$P4" ]
then ok; else bad "p1=$P1 | p2=$P2 | p3=$P3 | p4=$P4"; fi

t "switch-llm.sh pins the local target on its register-llm.sh call"
if grep -qE 'DUPLO_TARGET=local DUPLO_BASE=.* \\$' scripts/switch-llm.sh && grep -A1 'DUPLO_TARGET=local DUPLO_BASE=' scripts/switch-llm.sh | grep -q 'register-llm.sh'; then ok; else bad "not pinned"; fi

t "_target.sh: an explicit local target wins over a remote one in the env file"
ENVF="$TMP/env"; printf 'DUPLO_TARGET=remote\nDUPLO_HOST=https://remote.example\nDUPLO_TOKEN=fixture\nDUPLO_ADMIN_TOKEN=local\n' > "$ENVF"
BASE="$(DUPLO_ENV_FILE="$ENVF" DUPLO_TARGET=local DUPLO_BASE=http://localhost:60021 \
  bash -c 'source scripts/_target.sh; require_local_target t && echo "$BASE_URL"' 2>&1)"
if [ "$BASE" = "http://localhost:60021" ]; then ok; else bad "got: $BASE"; fi

t "bash -n on run.sh and the register scripts"
if bash -n run.sh scripts/_target.sh scripts/switch-llm.sh scripts/register-*.sh; then ok; else bad "syntax"; fi

echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
