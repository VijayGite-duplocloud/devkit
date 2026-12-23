#!/usr/bin/env bash
# Checks deploy-extension.sh's hand-off to the installer service, and the cases that still POST the zip.
#
# Runs the script from a temp copy of the kit with stub `docker` and `curl` first on PATH, so it never reaches a real
# runtime or studio. The stub `docker` reports an installer container while $STUB/up exists, and `cp` returns
# $STUB/status.json as the tar stream the real one writes.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
PASS=0; FAIL=0
t()   { printf '  %s … ' "$1"; }
ok()  { echo "ok"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

command -v python3 >/dev/null 2>&1 || { echo "skipped: needs python3"; exit 0; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
KIT="$TMP/kit"; STUB="$TMP/stub"
mkdir -p "$KIT/scripts" "$KIT/extensions/demo/dist" "$TMP/bin" "$STUB"
cp scripts/deploy-extension.sh scripts/_target.sh scripts/_runtime.sh "$KIT/scripts/"
printf 'DUPLO_ADMIN_TOKEN=fixture\nRUNTIME=docker\n' > "$KIT/.env"

ZIP=extensions/demo/dist/agent.zip
python3 - "$KIT/$ZIP" <<'PY'
import json, sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("manifest.json", json.dumps({"id": "x.demo", "version": "1.0.0"}))
PY
cp "$KIT/$ZIP" "$KIT/outside.zip"
SHA="$(python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$KIT/$ZIP")"

cat > "$TMP/bin/docker" <<'SH'
#!/usr/bin/env bash
case "$1" in
  ps) [ -f "$STUB/up" ] && echo stub-installer ;;
  cp) [ -f "$STUB/status.json" ] || exit 1
      python3 -c 'import sys, tarfile
with tarfile.open(fileobj=sys.stdout.buffer, mode="w|") as t:
    t.add(sys.argv[1], arcname="installer-status.json")' "$STUB/status.json" ;;
esac
SH
cat > "$TMP/bin/curl" <<'SH'
#!/usr/bin/env bash
# Logs argv, and the contents of any `-H @file` header file while it still exists. A load-bundle call answers with
# $STUB/http (default 200) and writes $STUB/body to the -o file.
echo "$*" >> "$STUB/curl.log"
prev=; out=
for a in "$@"; do
  case "$prev" in
    -o) out="$a" ;;
    -H) case "$a" in @*) cat "${a#@}" >> "$STUB/headers.log" ;; esac ;;
  esac
  prev="$a"
done
case "$*" in
  # The probe in scripts/_target.sh: a platform with the agent names answers sdk-version, an older one has no such route.
  *agent-studio/sdk-version*) if [ -f "$STUB/agent-platform" ]; then printf '{"version":"1.4.0"}\n200'; else printf '\n404'; fi ;;
  *load-bundle*)
    [ -n "$out" ] && { cat "$STUB/body" 2>/dev/null || true; } > "$out"
    printf '%s' "$(cat "$STUB/http" 2>/dev/null || echo 200)" ;;
esac
SH
chmod +x "$TMP/bin/docker" "$TMP/bin/curl"

# status OUTCOME [REASON] [APPLIED_SHA] [ENABLED] -> a status record holding one x.demo item at this zip's digest.
status() {
  python3 - "$STUB/status.json" "$SHA" "$@" <<'PY'
import json, sys
path, sha, outcome = sys.argv[1], sys.argv[2], sys.argv[3]
extra = sys.argv[4:]
reason, applied, enabled = extra + ["", "", "true"][len(extra):]
item = {"id": "x.demo", "declaredVersion": "1.0.0", "bundleSha256": sha if outcome != "other-digest" else "f" * 64,
        "outcome": "converged" if outcome == "other-digest" else outcome, "reason": reason, "detail": ""}
res = {"outcome": item["outcome"], "reason": "", "effective": {"enabled": enabled}, "items": [item]}
st = {"applied": [{"id": "x.demo", "version": "1.0.0", "bundleSha256": applied}] if applied else []}
json.dump({"extensions": json.dumps(res), "extensionsState": json.dumps(st)}, open(path, "w"))
PY
}

# run ZIP [VAR=value…] -> runs the copy with only the fixture .env and the stubs, leaving stdout+stderr in $OUT.
run() {
  local zip="$1"; shift
  : > "$STUB/curl.log"; : > "$STUB/headers.log"
  OUT="$(cd "$KIT" && env -u DUPLO_TARGET -u DUPLO_HOST -u DUPLO_TOKEN -u DUPLO_BASE -u DUPLO_ADMIN_TOKEN \
    -u DUPLO_ENV_FILE -u RUNTIME -u COMPOSE_PROJECT_NAME PATH="$TMP/bin:$PATH" STUB="$STUB" INSTALLER_WAIT_SECONDS=0 \
    "$@" ./scripts/deploy-extension.sh "$zip" 2>&1)"
  RC=$?
}
posted() { grep -q load-bundle "$STUB/curl.log"; }

echo "deploy-extension.sh installer hand-off:"

touch "$STUB/up"

t "a build the installer reports converged exits 0 without a POST"
status converged; run "$ZIP"
if [ "$RC" = 0 ] && grep -q 'Installed x.demo v1.0.0' <<<"$OUT" && ! posted; then ok; else bad "rc=$RC: $OUT"; fi

t "a build already installed from this digest exits 0"
status already "" "$SHA"; run "$ZIP"
if [ "$RC" = 0 ] && ! posted; then ok; else bad "rc=$RC: $OUT"; fi

t "a same-version rebuild over a load the installer did not make fails naming the bump"
status already; run "$ZIP"
if [ "$RC" = 1 ] && grep -q 'Bump manifest.version' <<<"$OUT" && ! posted; then ok; else bad "rc=$RC: $OUT"; fi

t "a held build fails with the installer's reason"
status skipped held-after-failure; run "$ZIP"
if [ "$RC" = 1 ] && grep -q 'skipped: held-after-failure' <<<"$OUT" && ! posted; then ok; else bad "rc=$RC: $OUT"; fi

t "a build the installer never reports times out pointing at the troubleshooting entry"
status other-digest; run "$ZIP"
if [ "$RC" = 1 ] && grep -q 'has not reported this build' <<<"$OUT" && grep -q 'docs/troubleshooting.md' <<<"$OUT" \
    && ! posted; then ok; else bad "rc=$RC: $OUT"; fi

echo
echo "deploy-extension.sh posts the zip itself:"

t "with EXTENSIONS_ENABLED=false"
status converged "" "" false; run "$ZIP"
if [ "$RC" = 0 ] && posted; then ok; else bad "rc=$RC: $OUT"; fi

t "for an id in EXTENSIONS_EXCLUDE"
status skipped excluded-by-customer-file; run "$ZIP"
if [ "$RC" = 0 ] && posted; then ok; else bad "rc=$RC: $OUT"; fi

t "for a build the installer does not take as an install request"
status skipped install-not-requested; run "$ZIP"
if [ "$RC" = 0 ] && posted; then ok; else bad "rc=$RC: $OUT"; fi

t "for a zip outside extensions/"
status converged; run outside.zip
if [ "$RC" = 0 ] && posted; then ok; else bad "rc=$RC: $OUT"; fi

t "on a remote target"
run "$ZIP" DUPLO_TARGET=remote DUPLO_HOST=https://remote.example DUPLO_TOKEN=fixture
if [ "$RC" = 0 ] && grep -q 'https://remote.example/v1/aiservicedesk/admin/extensions/load-bundle' "$STUB/curl.log"
then ok; else bad "rc=$RC: $OUT"; fi

t "on a remote platform that has the agent names, loads through admin/agents"
touch "$STUB/agent-platform"
run "$ZIP" DUPLO_TARGET=remote DUPLO_HOST=https://remote.example DUPLO_TOKEN=fixture
if [ "$RC" = 0 ] && grep -q 'https://remote.example/v1/aiservicedesk/admin/agents/load-bundle' "$STUB/curl.log" \
   && ! grep -q 'admin/extensions' "$STUB/curl.log"
then ok; else bad "rc=$RC: $OUT"; fi
rm -f "$STUB/agent-platform"

t "on a remote platform that predates the agent names, loads through admin/extensions"
run "$ZIP" DUPLO_TARGET=remote DUPLO_HOST=https://remote.example DUPLO_TOKEN=fixture
if [ "$RC" = 0 ] && grep -q 'https://remote.example/v1/aiservicedesk/admin/extensions/load-bundle' "$STUB/curl.log" \
   && ! grep -q 'admin/agents' "$STUB/curl.log"
then ok; else bad "rc=$RC: $OUT"; fi

rm -f "$STUB/up"
t "with no installer container running"
run "$ZIP"
if [ "$RC" = 0 ] && posted; then ok; else bad "rc=$RC: $OUT"; fi

echo
echo "deploy-extension.sh sends the signature beside the zip:"

SIG='eyJhbGciOiJFUzI1NiJ9.eyJpZCI6IngifQ.c2ln'
SIGHDR="X-Duplo-Extension-Signature: $SIG"
unsigned() { rm -f "$KIT/$ZIP.sig" "$STUB/http" "$STUB/body"; }

t "a .sig beside the zip goes out as the header, trimmed of BOM and line ending"
unsigned; printf '\357\273\277%s\r\n' "$SIG" > "$KIT/$ZIP.sig"; run "$ZIP"
if [ "$RC" = 0 ] && grep -qxF "$SIGHDR" "$STUB/headers.log" && grep -q 'Signed: agent.zip.sig' <<<"$OUT"; then ok
else bad "rc=$RC: $OUT"; fi

t "the signature stays out of curl's arguments and the script's output"
if ! grep -qF "$SIG" "$STUB/curl.log" && ! grep -qF "$SIG" <<<"$OUT"; then ok; else bad "leaked: $OUT"; fi

t "a .sig the portal refuses fails with the refusal, once, and without an unsigned retry"
unsigned; printf '%s\n' "$SIG" > "$KIT/$ZIP.sig"; printf 400 > "$STUB/http"
printf '%s' 'Extension signature refused: digest_mismatch' > "$STUB/body"; run "$ZIP"
if [ "$RC" = 1 ] && grep -q 'digest_mismatch' <<<"$OUT" && grep -q 'this exact zip' <<<"$OUT" \
    && [ "$(grep -c load-bundle "$STUB/curl.log")" = 1 ]; then ok; else bad "rc=$RC: $OUT"; fi

t "no .sig sends no signature header and prints no Signed line"
unsigned; run "$ZIP"
if [ "$RC" = 0 ] && ! grep -q 'X-Duplo-Extension-Signature' "$STUB/headers.log" "$STUB/curl.log" \
    && ! grep -q 'Signed:' <<<"$OUT"; then ok; else bad "rc=$RC: $OUT"; fi

t "signature_required with no .sig says how to sign"
unsigned; printf 400 > "$STUB/http"
printf '%s' 'Extension signature refused: signature_required. This license requires every extension to be signed.' > "$STUB/body"
run "$ZIP"
if [ "$RC" = 1 ] && grep -q 'signature_required' <<<"$OUT" && grep -q 'extension-sign' <<<"$OUT" \
    && grep -q 'redeploy' <<<"$OUT"; then ok; else bad "rc=$RC: $OUT"; fi

t "an empty .sig warns, then deploys unsigned"
unsigned; : > "$KIT/$ZIP.sig"; run "$ZIP"
if [ "$RC" = 0 ] && grep -q 'WARNING: agent.zip.sig is empty' <<<"$OUT" && grep -q 'unsigned' <<<"$OUT" \
    && ! grep -q 'X-Duplo-Extension-Signature' "$STUB/headers.log" "$STUB/curl.log" \
    && ! grep -q 'Signed:' <<<"$OUT"; then ok; else bad "rc=$RC: $OUT"; fi

t "a whitespace-only .sig warns the same way"
unsigned; printf ' \r\n\t\n' > "$KIT/$ZIP.sig"; run "$ZIP"
if [ "$RC" = 0 ] && grep -q 'WARNING: agent.zip.sig is empty' <<<"$OUT" \
    && ! grep -q 'X-Duplo-Extension-Signature' "$STUB/headers.log" "$STUB/curl.log"; then ok; else bad "rc=$RC: $OUT"; fi

t "signature_required after an empty .sig says the .sig is empty, not that it is missing"
unsigned; : > "$KIT/$ZIP.sig"; printf 400 > "$STUB/http"
printf '%s' 'Extension signature refused: signature_required. This license requires every extension to be signed.' > "$STUB/body"
run "$ZIP"
if [ "$RC" = 1 ] && grep -q 'is empty' <<<"$OUT" && ! grep -q 'sits beside the zip' <<<"$OUT" \
    && grep -q 'extension-sign' <<<"$OUT"; then ok; else bad "rc=$RC: $OUT"; fi

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
