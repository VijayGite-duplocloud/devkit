#!/usr/bin/env bash
# Checks the "non-Claude models go through an LLM gateway" guidance (DUPLOAI-5308): run.sh prints a note
# under the interactive provider menu pointing at docs/llm-gateways.md, that page exists with the sections
# the ticket asks for, and README / docs index / prerequisites / FAQ link to it.
# Static checks plus gateway_menu_note() run in isolation — nothing here starts the stack or touches .env.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
PASS=0; FAIL=0
t()   { printf '  %s … ' "$1"; }
ok()  { echo "ok"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
PAGE=docs/llm-gateways.md

echo "run.sh non-Claude model note:"

t "run.sh and the gateway helper are syntactically valid"
if bash -n run.sh && bash -n scripts/_provider_gateway.sh; then ok; else bad "syntax"; fi

t "gateway_menu_note prints the note to stderr only"
NOTE_ERR="$( (. scripts/_provider_gateway.sh && gateway_menu_note) 2>&1 >/dev/null )"
NOTE_OUT="$( (. scripts/_provider_gateway.sh && gateway_menu_note) 2>/dev/null )"
if [ -z "$NOTE_OUT" ] && grep -q 'Gemini' <<<"$NOTE_ERR" && grep -q 'LLM gateway' <<<"$NOTE_ERR" \
   && grep -q "$PAGE" <<<"$NOTE_ERR"; then ok; else bad "note text/stream: '$NOTE_ERR'"; fi

t "the path the note prints exists"
P="$(grep -o 'docs/[A-Za-z0-9_./-]*\.md' <<<"$NOTE_ERR" | head -1)"
if [ -n "$P" ] && [ -f "$P" ]; then ok; else bad "'$P' does not exist"; fi

t "run.sh calls gateway_menu_note under both menu variants"
if [ "$(grep -cE '^\s*gateway_menu_note\s*$' run.sh)" = 2 ] \
   && [ "$(grep -B1 -E "^\s*prompt MODEL 'Enter 1, 2, 3" run.sh | grep -cE '^\s*gateway_menu_note\s*$')" = 2 ]; then ok
else bad "expected gateway_menu_note directly before each 'prompt MODEL'"; fi

t "both calls are inside the interactive menu block (non-interactive runs print nothing new)"
BLOCK="$(awk '/^MODEL="\$F_MODEL"/,/^case "\$MODEL" in 1\)/' run.sh)"
if [ "$(grep -cE '^\s*gateway_menu_note\s*$' <<<"$BLOCK")" = 2 ] \
   && grep -q '\[ -z "\$MODEL" \]' <<<"$BLOCK"; then ok; else bad "call outside the menu block"; fi

echo "docs/llm-gateways.md:"

t "page exists"
if [ -f "$PAGE" ]; then ok; else bad "missing"; fi

t "page has the ticket's sections"
MISS=""; for h in 'Why a gateway' 'You bring the gateway' 'Gemini' 'Caveats' 'Which gateway'; do
  grep -qE "^##+ .*$h" "$PAGE" 2>/dev/null || MISS="$MISS '$h'"
done; if [ -z "$MISS" ]; then ok; else bad "missing headings:$MISS"; fi

t "page covers the known caveats"
MISS=""; for s in 262144 200000 host.docker.internal --gateway-disable-betas 'Snowflake Cortex'; do
  grep -qF -- "$s" "$PAGE" 2>/dev/null || MISS="$MISS $s"
done; if [ -z "$MISS" ]; then ok; else bad "missing:$MISS"; fi

echo "links to the page:"

for f in README.md docs/README.md docs/getting-started/prerequisites.md docs/faq.md; do
  t "$f links to llm-gateways.md and the link resolves"
  L="$(grep -oE '\]\([^)]*llm-gateways\.md[^)]*\)' "$f" | head -1 | sed -E 's/^\]\(//; s/\)$//; s/#.*$//')"
  if [ -n "$L" ] && [ -f "$(dirname "$f")/$L" ]; then ok; else bad "link '${L:-none}'"; fi
done

t "FAQ no longer lists only Anthropic / Azure / Bedrock"
if ! grep -qE 'Anthropic, Azure,? or (AWS )?Bedrock|Anthropic, Azure AI Foundry, or AWS Bedrock' docs/faq.md \
   && grep -qi 'gateway' docs/faq.md && grep -qi 'subscription' docs/faq.md; then ok; else bad "stale provider list"; fi

echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
