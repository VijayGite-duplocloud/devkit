#!/usr/bin/env bash
# Tests for scripts/_naming.sh — the extension naming gate build-extension.sh runs before building, including the
# naming.legacy opt-out. Usage: ./tests/test-naming-gate.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
# shellcheck source=../scripts/_naming.sh
source scripts/_naming.sh

PASS=0; FAIL=0
t()   { printf '  %s … ' "$1"; }
ok()  { echo "ok"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# new_ext <naming json or null> <restSegment> <route path> <collection>: an extension dir with a manifest and
# one backend file carrying the collection name.
new_ext() {
  D="$TMP/extensions/ext.$RANDOM"; mkdir -p "$D/backend"
  jq -n --argjson naming "$1" --arg seg "$2" --arg path "$3" \
    '{id:"duplo.demo",version:"1.0.0",resources:[{restSegment:$seg}],frontend:{routes:[{path:$path}]}}
     + (if $naming == null then {} else {naming:$naming} end)' > "$D/manifest.json"
  printf '[BsonCollection("%s")]\npublic class Thing {}\n' "$4" > "$D/backend/Thing.cs"
}
run() { OUT="$(naming_gate "$D" "$D/manifest.json" 2>&1)"; RC=$?; }

t "a compliant extension passes"
new_ext null extensions/things extensions/things extension_things; run
if [ "$RC" = 0 ]; then ok; else bad "rc=$RC out=$OUT"; fi

# The platform's own environment routes: agent-studio is the agent name, extension-studio the original. An agent's
# controller may sit under either (or under environment/extensions/), but not under any other environment/ prefix.
for seg in extensions/things agent-studio extension-studio; do
  t "a controller route under environment/$seg is accepted"
  new_ext null extensions/things extensions/things extension_things
  printf '[Route("v1/aiservicedesk/user/data/workspaces/{workspaceId}/environment/%s")]\npublic class ThingsController\n{\n}\n' "$seg" > "$D/backend/ThingsController.cs"; run
  if [ "$RC" = 0 ] && ! grep -q "controller route not under" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi
done

# A platform route name must end at a name boundary: a longer name that merely starts with it is another route.
for seg in agent-studio/things agent-studio extension-studio/things; do
  t "environment/$seg is accepted (the name ends at a boundary)"
  new_ext null extensions/things extensions/things extension_things
  printf '[Route("v1/aiservicedesk/user/data/workspaces/{workspaceId}/environment/%s")]\npublic class ThingsController\n{\n}\n' "$seg" > "$D/backend/ThingsController.cs"; run
  if [ "$RC" = 0 ] && ! grep -q "controller route not under" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi
done
for seg in agent-studio-evil/x extension-studio-evil/x agent-studios agent-studio_x/y; do
  t "environment/$seg is rejected (it only starts with a platform route name)"
  new_ext null extensions/things extensions/things extension_things
  printf '[Route("v1/aiservicedesk/user/data/workspaces/{workspaceId}/environment/%s")]\npublic class ThingsController\n{\n}\n' "$seg" > "$D/backend/ThingsController.cs"; run
  if [ "$RC" = 1 ] && grep -q "controller route not under 'environment/extensions/'" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi
done

t "a skill callback under agent-studio/<id> is not flagged, one under agent-studio-evil/ is"
new_ext null extensions/things extensions/things extension_things
mkdir -p "$D/skills/s"
printf 'curl "$BASE/v1/aiservicedesk/user/data/workspaces/$WS/environment/agent-studio/$ID/status"\ncurl "$BASE/v1/aiservicedesk/user/data/workspaces/$WS/environment/agent-studio-evil/$ID/status"\n' > "$D/skills/s/SKILL.md"; run
if grep -q "skill callback URL(s) not under" <<<"$OUT" && grep -q "agent-studio-evil" <<<"$OUT" && ! grep -q "environment/agent-studio/\$ID" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "a controller route under any other environment/ prefix is still rejected"
new_ext null extensions/things extensions/things extension_things
printf '[Route("v1/aiservicedesk/user/data/workspaces/{workspaceId}/environment/aws/things")]\npublic class ThingsController\n{\n}\n' > "$D/backend/ThingsController.cs"; run
if [ "$RC" = 1 ] && grep -q "controller route not under 'environment/extensions/'" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "non-namespaced names fail without the opt-out"
new_ext null Networks clouds/network-baselines networks; run
if [ "$RC" = 1 ] && grep -q "restSegment 'Networks' must start with 'extensions/'" <<<"$OUT" \
   && grep -q "frontend.routes\[\].path 'clouds/network-baselines'" <<<"$OUT" \
   && grep -q "BsonCollection(\"networks\")\] must be prefixed 'extension_'" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "naming.legacy with a reason skips the namespacing rules and prints the reason"
new_ext '{"legacy":true,"reason":"Live customer data predates extension naming"}' Networks clouds/network-baselines networks; run
if [ "$RC" = 0 ] && grep -q "naming.legacy: Live customer data predates extension naming" <<<"$OUT" \
   && ! grep -q "✗" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "naming.legacy with an empty reason fails"
new_ext '{"legacy":true,"reason":"   "}' Networks clouds/network-baselines networks; run
if [ "$RC" = 1 ] && grep -q "naming.reason is empty" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "naming.legacy still rejects the deprecated frontend.menu key"
new_ext '{"legacy":true,"reason":"keeps built-in URLs"}' Networks clouds/network-baselines networks
jq '.frontend.menu = {title:"x"}' "$D/manifest.json" > "$D/m.json" && mv "$D/m.json" "$D/manifest.json"; run
if [ "$RC" = 1 ] && grep -q "legacy 'frontend.menu' is deprecated" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "naming.legacy still requires every menu link to resolve to one of the agent's own routes"
new_ext '{"legacy":true,"reason":"keeps built-in URLs"}' Networks clouds/network-baselines networks
jq '.frontend.menus = [{id:"x",title:"X",children:[{id:"y",title:"Y",relativeUrl:"clouds/faults"}]}]' "$D/manifest.json" > "$D/m.json" && mv "$D/m.json" "$D/manifest.json"; run
if [ "$RC" = 1 ] && grep -q "menu link 'clouds/faults'" <<<"$OUT" \
   && ! grep -q "must start with 'extensions/'" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "naming.legacy passes when its menu links match its own routes"
new_ext '{"legacy":true,"reason":"keeps built-in URLs"}' Networks clouds/network-baselines networks
jq '.frontend.menus = [{id:"x",title:"X",children:[{id:"y",title:"Y",relativeUrl:"clouds/network-baselines"}]}]' "$D/manifest.json" > "$D/m.json" && mv "$D/m.json" "$D/manifest.json"; run
if [ "$RC" = 0 ]; then ok; else bad "rc=$RC out=$OUT"; fi

t "naming.legacy still requires [Authorize] on a plain controller"
new_ext '{"legacy":true,"reason":"keeps built-in URLs"}' Networks clouds/network-baselines networks
printf '[Route("v1/aiservicedesk/user/data/workspaces/{workspaceId}/environment/aws/things")]\npublic class ThingsController : ControllerBase\n{\n}\n' > "$D/backend/ThingsController.cs"; run
if [ "$RC" = 1 ] && grep -q "ThingsController.cs: a controller deriving from ControllerBase/Controller must carry \[Authorize\]" <<<"$OUT" \
   && ! grep -q "not under 'environment/extensions/'" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "naming.legacy keeps an admin controller's pre-agent route but still requires the admin data prefix"
new_ext '{"legacy":true,"reason":"keeps built-in URLs"}' Networks clouds/network-baselines networks
printf '[AccessControl(Parent = typeof(Workspace), ParentIdProperty = "OwnerWorkspaceId")]\n[Route("v1/aiservicedesk/admin/data/environment/faults")]\npublic class AdminThingsController : AdminResourcesController<Thing>\n{\n}\n' > "$D/backend/AdminThingsController.cs"; run
rc_ok=$RC; out_ok=$OUT
printf '[AccessControl(Parent = typeof(Workspace), ParentIdProperty = "OwnerWorkspaceId")]\n[Route("v1/aiservicedesk/user/data/faults")]\npublic class AdminThingsController : AdminResourcesController<Thing>\n{\n}\n' > "$D/backend/AdminThingsController.cs"; run
if [ "$rc_ok" = 0 ] && [ "$RC" = 1 ] && grep -q "must be routed at 'v1/aiservicedesk/admin/data/environment/<…>'" <<<"$OUT"; then ok
else bad "legacy-ok rc=$rc_ok out=$out_ok | bad-route rc=$RC out=$OUT"; fi

t "naming.legacy still requires the frontend REST_SEGMENT to equal the manifest restSegment"
new_ext '{"legacy":true,"reason":"keeps built-in URLs"}' Networks clouds/network-baselines networks
mkdir -p "$D/frontend/src"; printf "const REST_SEGMENT = 'Network';\n" > "$D/frontend/src/network.service.ts"; run
if [ "$RC" = 1 ] && grep -q "frontend REST_SEGMENT 'Network' != manifest restSegment 'Networks'" <<<"$OUT" \
   && ! grep -q "must be the full 'extensions/<…>' path" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "naming.legacy accepts a bare pre-agent REST_SEGMENT that equals the manifest restSegment"
new_ext '{"legacy":true,"reason":"keeps built-in URLs"}' Networks clouds/network-baselines networks
mkdir -p "$D/frontend/src"; printf "const REST_SEGMENT = 'Networks';\n" > "$D/frontend/src/network.service.ts"; run
if [ "$RC" = 0 ]; then ok; else bad "rc=$RC out=$OUT"; fi

t "without the opt-out a bare REST_SEGMENT fails the extensions/ prefix check"
new_ext null extensions/things extensions/things extension_things
mkdir -p "$D/frontend/src"; printf "const REST_SEGMENT = 'things';\n" > "$D/frontend/src/thing.service.ts"; run
if [ "$RC" = 1 ] && grep -q "frontend REST_SEGMENT 'things' must be the full 'extensions/<…>' path" <<<"$OUT" \
   && grep -q "frontend REST_SEGMENT 'things' != manifest restSegment 'extensions/things'" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "without the opt-out an admin controller must sit under admin/data/environment/extensions/"
new_ext null extensions/things extensions/things extension_things
printf '[AccessControl(Parent = typeof(Workspace), ParentIdProperty = "OwnerWorkspaceId")]\n[Route("v1/aiservicedesk/admin/data/environment/faults")]\npublic class AdminThingsController : AdminResourcesController<Thing>\n{\n}\n' > "$D/backend/AdminThingsController.cs"; run
if [ "$RC" = 1 ] && grep -q "must be routed at 'v1/aiservicedesk/admin/data/environment/extensions/<…>'" <<<"$OUT"; then ok; else bad "rc=$RC out=$OUT"; fi

t "NAMING_HAS_ADMIN reports an admin-scoped backend to build-extension.sh, and clears for a workspace-only one"
new_ext null extensions/things extensions/things extension_things
printf '[AccessControl(Parent = typeof(Workspace), ParentIdProperty = "OwnerWorkspaceId")]\n[Route("v1/aiservicedesk/admin/data/environment/extensions/things")]\npublic class AdminThingsController : AdminResourcesController<Thing>\n{\n}\n' > "$D/backend/AdminThingsController.cs"
naming_gate "$D" "$D/manifest.json" >/dev/null 2>&1; admin_flag="${NAMING_HAS_ADMIN:-unset}"
new_ext null extensions/things extensions/things extension_things
naming_gate "$D" "$D/manifest.json" >/dev/null 2>&1; ws_flag="${NAMING_HAS_ADMIN:-unset}"
if [ "$admin_flag" = 1 ] && [ "$ws_flag" = 0 ]; then ok; else bad "admin=$admin_flag workspace-only=$ws_flag"; fi

echo
echo "passed $PASS, failed $FAIL"
[ "$FAIL" -eq 0 ]
