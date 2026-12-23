# shellcheck shell=bash
# Sourced by scripts/build-extension.sh — the agent naming gate, kept apart so tests can call it directly.
#
# The platform shares one runtime across all agents, so every customer-facing name MUST be namespaced under
# extensions/ (and Mongo collections under extension_). A non-conforming bundle silently collides with built-ins at
# runtime (e.g. a clouds/ FE route resolves to the built-in module → blank page). See
# .claude/skills/duplo-extension-dev/reference/00-naming.md
#
# One exception: an agent that takes over an existing built-in feature keeps that feature's customer URLs and
# collections, declared in its manifest as  "naming": { "legacy": true, "reason": "<why>" }. That skips only the
# namespacing rules (extensions/, extension_, environment/extensions/), needs a reason, and prints it on every
# build. Every structural rule — REST_SEGMENT equals the manifest restSegment, menu links resolve to the agent's own
# routes, scope, admin controllers, [Authorize], setup, header actions, template leftovers — still applies to a
# legacy agent.

_NAMING_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# jq with CRs dropped: Windows jq ends lines with CRLF, and `read` keeps the CR, so a value would carry it into the
# checks and the ✗ messages (command substitution already strips it under Git Bash; the read loops do not).
_naming_jq() { jq "$@" | tr -d '\r'; }

# naming_gate DIR MANIFEST — prints ✗ lines to stderr; returns 1 when any rule is violated. Also sets the global
# NAMING_HAS_ADMIN to 1 when the backend has an admin-scoped controller, else 0: build-extension.sh reads it to
# check the host SDK can load admin-scoped resources. Call it directly, not in a subshell, to see it.
naming_gate() {
  local DIR="$1" MANIFEST="$2" viol=0 legacy=0 reason seg p u m name r bad fe_segs nres want hits
  local has_admin=0 has_ws=0 f route a sc n admin_prefix
  if [ "$(_naming_jq -r '.naming.legacy // false' "$MANIFEST")" = true ]; then
    legacy=1
    reason=$(_naming_jq -r '.naming.reason // ""' "$MANIFEST")
    if [ -z "${reason//[[:space:]]/}" ]; then
      echo "  ✗ naming.legacy is true but naming.reason is empty — say why this agent keeps its pre-agent names" >&2
      viol=1
    else
      echo "    naming.legacy: $reason (extensions/ and extension_ namespacing skipped)"
    fi
  fi

  # The FE services' REST_SEGMENT constants, read once: the namespacing rules check their prefix, the structural rules
  # their parity with the manifest. `|| true`: a frontend with no REST_SEGMENT constant must not abort under pipefail.
  fe_segs=
  if [ -d "$DIR/frontend/src" ]; then
    fe_segs=$( { grep -rhoE "REST_SEGMENT[[:space:]]*=[[:space:]]*'[^']+'" "$DIR/frontend/src" 2>/dev/null || true; } \
              | sed -E "s/.*'([^']+)'.*/\1/" | sort -u)
  fi

  # ── Namespacing rules (skipped by naming.legacy) ──────────────────────────────────────────────────────────────
  if [ "$legacy" = 0 ]; then
    # Top-level resources must namespace their own restSegment. A nested child (has a `parent` block) is exempt: its
    # restSegment is a leaf and the namespacing comes from parent.routeSegment (checked below) — its route is
    # …/extensions/<parent>/{parentId}/<leaf>.
    while IFS= read -r seg; do
      case "$seg" in extensions/*) ;; "") ;; *)
        echo "  ✗ resources[].restSegment '$seg' must start with 'extensions/' (e.g. extensions/$seg)" >&2; viol=1 ;;
      esac
    done < <(_naming_jq -r '.resources[]? | select(.parent == null) | .restSegment // empty' "$MANIFEST")
    while IFS= read -r seg; do
      case "$seg" in extensions/*) ;; "") ;; *)
        echo "  ✗ resources[].parent.routeSegment '$seg' must start with 'extensions/' (match the parent's restSegment)" >&2; viol=1 ;;
      esac
    done < <(_naming_jq -r '.resources[]?.parent?.routeSegment // empty' "$MANIFEST")
    while IFS= read -r p; do
      case "$p" in extensions/*) ;; "") ;; *)
        echo "  ✗ frontend.routes[].path '$p' must start with 'extensions/' (never 'clouds/')" >&2; viol=1 ;;
      esac
    done < <(_naming_jq -r '.frontend.routes[]?.path // empty' "$MANIFEST")
    while IFS= read -r u; do
      case "$u" in extensions/*) ;; "") ;; *)
        echo "  ✗ frontend.menus relativeUrl '$u' must start with 'extensions/' (never 'clouds/')" >&2; viol=1 ;;
      esac
    done < <(_naming_jq -r '.frontend.menus // [] | .. | objects | .relativeUrl? // empty' "$MANIFEST")
    while IFS= read -r m; do
      name=$(printf '%s' "$m" | sed -E 's/.*BsonCollection\("([^"]*)".*/\1/')
      case "$name" in extension_*) ;; *)
        echo "  ✗ [BsonCollection(\"$name\")] must be prefixed 'extension_' (e.g. extension_$name)" >&2; viol=1 ;;
      esac
    done < <(grep -rhoE 'BsonCollection\("[^"]*"\)' "$DIR/backend" 2>/dev/null || true)
    # The platform's own environment routes end at a name boundary: 'agent-studio' / 'extension-studio' alone or followed by
    # '/', a quote or the end of the line, but never by more name characters ('agent-studio-evil' is another route).
    while IFS= read -r r; do
      printf '%s' "$r" | grep -qE 'environment/(extensions/|(extension-studio|agent-studio)([^A-Za-z0-9_-]|$))' && continue
      echo "  ✗ controller route not under 'environment/extensions/': $r" >&2; viol=1
    done < <(grep -rhoE 'Route\("[^"]*environment/[^"]*"\)' "$DIR/backend" 2>/dev/null || true)
    if [ -d "$DIR/skills" ]; then
      bad=$(grep -rnE 'environment/[a-z0-9-]+' "$DIR/skills" 2>/dev/null \
            | grep -vE 'environment/(extensions/|(extension-studio|agent-studio)([^A-Za-z0-9_-]|$))' | grep -vE 'environment/\{' || true)
      [ -n "$bad" ] && { echo "  ! skill callback URL(s) not under 'environment/extensions/' — confirm they target this agent's restSegment:" >&2; printf '%s\n' "$bad" | sed 's/^/      /' >&2; }
    fi
    # The FE service builds its data URL from REST_SEGMENT, which MUST be the full 'extensions/<…>' path. A bare leaf
    # 404s every list/get/create/view-template call — the #1 scaffolding pitfall. See reference/00-naming.md.
    while IFS= read -r seg; do
      [ -n "$seg" ] || continue
      case "$seg" in extensions/*) ;; *)
        echo "  ✗ frontend REST_SEGMENT '$seg' must be the full 'extensions/<…>' path (== manifest restSegment), not a bare leaf — it 404s" >&2; viol=1 ;;
      esac
    done <<EOF
$fe_segs
EOF
  fi

  # ── Structural rules (every agent, legacy included) ───────────────────────────────────────────────────────────
  # Frontend ↔ backend route parity: with a single top-level resource, every REST_SEGMENT must equal the manifest
  # restSegment, or the FE calls a route the backend does not serve and every list/get/create 404s. Only the
  # 'extensions/' prefix above is namespacing; this equality holds for a legacy agent's pre-agent segment too.
  nres=$(_naming_jq -r '[.resources[]? | select(.parent == null)] | length' "$MANIFEST")
  if [ "$nres" = "1" ] && [ -n "$fe_segs" ]; then
    want=$(_naming_jq -r '[.resources[]? | select(.parent == null)][0].restSegment' "$MANIFEST")
    while IFS= read -r seg; do
      [ -n "$seg" ] || continue
      [ "$seg" = "$want" ] || { echo "  ✗ frontend REST_SEGMENT '$seg' != manifest restSegment '$want' (they must be identical)" >&2; viol=1; }
    done <<EOF
$fe_segs
EOF
  fi
  if jq -e '.frontend.menu' "$MANIFEST" >/dev/null 2>&1; then
    echo "  ✗ legacy 'frontend.menu' is deprecated — use the 'frontend.menus' array" >&2; viol=1
  fi
  # shellcheck source=scripts/validate-header-actions.sh
  source "$_NAMING_DIR/validate-header-actions.sh"
  validate_header_actions "$MANIFEST" || viol=1
  # Admin agent scope (reference/21-admin-resources.md). An AdminResourcesController serves a route with no
  # {workspaceId}, gated by the Admin Workspace's grants, and owns its rows in the system Admin Workspace; a workspace
  # controller must never sit under the admin prefix. The manifest marks admin surfaces with "scope": "admin" on the
  # top-level menu node + its routes. A legacy agent keeps its pre-agent admin route, so only the admin data prefix
  # (not its extensions/ segment) is required of it.
  if [ "$legacy" = 1 ]; then admin_prefix='v1/aiservicedesk/admin/data/environment/'
  else admin_prefix='v1/aiservicedesk/admin/data/environment/extensions/'; fi
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    # `|| true`: a file with no Route(" attribute (a child that only routes its actions via [HttpPost("~/…")], or
    # one that names ResourcesController< in a comment) must not abort the script under pipefail.
    route=$( { grep -oE 'Route\("[^"]*"\)' "$f" || true; } | head -1 | sed -E 's/Route\("([^"]*)"\)/\1/')
    # A child controller often has no class-level [Route] and roots its actions instead (03-base-classes).
    [ -n "$route" ] || route=$( { grep -oE 'Http[A-Za-z]+\("~/[^"]*"' "$f" || true; } | head -1 | sed -E 's/.*"~\/([^"]*)"/\1/')
    if grep -qE ':[[:space:]]*AdminResourcesController<' "$f"; then
      has_admin=1
      case "$route" in "$admin_prefix"*) ;; *)
        echo "  ✗ $(basename "$f"): an AdminResourcesController must be routed at '$admin_prefix<…>' (got '$route')" >&2; viol=1 ;;
      esac
      # Mirrors the host's startup check: an admin controller whose entity is not a registered access node fails
      # the access registry rebuild, and the agent load is rolled back.
      grep -qE '^[[:space:]]*\[([^]/]*[,[:space:]])?AccessControl\(' "$f" || {
        echo "  ✗ $(basename "$f"): an AdminResourcesController must declare its access node — [AccessControl(Parent = typeof(Workspace), ParentIdProperty = \"OwnerWorkspaceId\")] — or the host rejects the load" >&2; viol=1; }
    elif grep -qE ':[[:space:]]*ChildResourceController<' "$f" && grep -qE 'override string GetWorkspaceIdFromRoute' "$f"; then
      # Admin child: the SDK has no admin ChildResourceController, so the agent's child controller
      # overrides GetWorkspaceIdFromRoute (+ the workspaceId actions) itself — see reference/21-admin-resources.md.
      has_admin=1
      case "$route" in "$admin_prefix"*) ;; *)
        echo "  ✗ $(basename "$f"): an admin child controller (overrides GetWorkspaceIdFromRoute) must be routed under '$admin_prefix<…>' (got '$route')" >&2; viol=1 ;;
      esac
      for a in CanDeprovision Deprovision ForceReconcile CreateTicket GetTicketStatus; do
        grep -qE "override[[:space:]]+(async[[:space:]]+)?Task<IActionResult>[[:space:]]+$a\(" "$f" || {
          echo "  ✗ $(basename "$f"): admin child controller must override $a with a [BindNever] string? workspaceId (the admin route has no {workspaceId}; otherwise it returns 400)" >&2; viol=1; }
      done
    elif grep -qE ':[[:space:]]*(ResourcesController|ChildResourceController)<' "$f"; then
      has_ws=1
      case "$route" in *aiservicedesk/admin/*)
        echo "  ✗ $(basename "$f"): '$route' is an admin route — derive from AdminResourcesController (or, for a child, override GetWorkspaceIdFromRoute; see reference/21-admin-resources.md)" >&2; viol=1 ;;
      esac
    fi
  done < <(grep -rlE 'Controller<' "$DIR/backend" --include='*.cs' 2>/dev/null | grep -vE '/(bin|obj)/' || true)
  while IFS= read -r sc; do
    echo "  ✗ frontend agent scope '$sc' must be 'workspace' or 'admin' (this is not a Provider scope)" >&2; viol=1
  done < <(_naming_jq -r '[.frontend.routes[]?.scope, .frontend.menus[]?.scope] | map(select(. != null and . != "workspace" and . != "admin")) | .[]' "$MANIFEST")
  while IFS= read -r n; do
    echo "  ✗ frontend.menus node '$n' sets the agent 'scope' — only the TOP-LEVEL node of a menu tree may (the whole tree follows it)" >&2; viol=1
  done < <(_naming_jq -r '.frontend.menus // [] | .[] | (.children // []) | .. | objects | select(has("scope")) | (.id // .title)' "$MANIFEST")
  while IFS=$'\t' read -r u sc; do
    [ -n "$u" ] || continue
    echo "  ✗ menu link '$u' is in a '$sc'-agent-scope menu tree but no frontend.routes[] entry has path '$u' with that agent scope (omitted = workspace)" >&2; viol=1
  done < <(_naming_jq -r '(.frontend.routes // []) as $r | .frontend.menus // [] | .[] | (.scope // "workspace") as $s
    | [.. | objects | .relativeUrl? // empty] | .[] as $u
    | select(([$r[] | select(.path == $u) | (.scope // "workspace")] | index($s)) == null) | "\($u)\t\($s)"' "$MANIFEST")
  # frontend.setup feeds the portal's "Agent Setup" nav; the portal silently ignores an invalid entry.
  bash "$_NAMING_DIR/validate-setup.sh" "$MANIFEST" || viol=1
  # A plain controller (ControllerBase/Controller, e.g. a read-only workspace view of an admin resource) gets no
  # authorization unless it says so: the host has no fallback policy, and only [Authorize] runs the tenant policy
  # (workspace membership; Admin Workspace grants on /aiservicedesk/admin). Resource controllers inherit it from their base.
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    # Attribute lines only (also `[ApiController, Authorize]`) — a doc comment mentioning [Authorize] must not count.
    grep -qE '^[[:space:]]*\[([^]/]*[,[:space:]])?Authorize([](,[:space:]]|$)' "$f" || {
      echo "  ✗ $(basename "$f"): a controller deriving from ControllerBase/Controller must carry [Authorize] — without it its routes are anonymous (see reference/21-admin-resources.md)" >&2; viol=1; }
  done < <(grep -rlE ':[[:space:]]*(ControllerBase|Controller)[[:space:]]*($|\{|,)' "$DIR/backend" --include='*.cs' 2>/dev/null | grep -vE '/(bin|obj)/' || true)
  if [ "$has_admin" = 1 ] && [ "$has_ws" = 0 ]; then
    if [ -d "$DIR/frontend/src" ] && ! grep -rqF 'admin/data/environment' "$DIR/frontend/src" 2>/dev/null; then
      echo "  ✗ the backend is admin-scoped but no frontend file calls '/v1/aiservicedesk/admin/data/environment/…' — point the FE service base() at the admin route" >&2; viol=1
    fi
    if [ -d "$DIR/skills" ] && grep -rqE 'user/data/workspaces/[^ ]*/environment/extensions/' "$DIR/skills" 2>/dev/null; then
      echo "  ! skill callback URL(s) use '…/user/data/workspaces/…' but the resource is admin-scoped — post to '…/admin/data/environment/extensions/<…>/{id}/status|results'" >&2
    fi
  fi
  # No leftover template identifiers in a renamed agent. Samples/templates may keep 'Hello' names (reference
  # code), but a real agent under extensions/<name>/ must rename the FE off the template (see the FE rename
  # table in reference/02-authoring-guide.md).
  case "$DIR" in
    *samples/*|*templates/*) ;;
    *)
      if [ -d "$DIR/frontend/src" ]; then
        hits=$(grep -rnE 'HelloService|HelloWorld|Hello World|hw-(add|list|view|root|setup)|hello\.service|HELLO_WORLD_TYPE|HelloSettings|helloworld[./]settings|type:[[:space:]]*['"'"'"]helloworld['"'"'"]' "$DIR/frontend/src" 2>/dev/null || true)
        if [ -n "$hits" ]; then
          echo "  ✗ frontend still has template 'Hello'/'hw-' identifiers — rename them to your resource:" >&2
          printf '%s\n' "$hits" | head -8 | sed 's/^/      /' >&2; viol=1
        fi
      fi
      if [ "$(_naming_jq -r '(.frontend.setup.relativeUrl)? // empty' "$MANIFEST" 2>/dev/null)" = "extensions/helloworld-setup" ]; then
        echo "  ✗ frontend.setup.relativeUrl is still the template's 'extensions/helloworld-setup' — use extensions/<idName>-setup (reference/02-authoring-guide.md)" >&2; viol=1
      fi ;;
  esac

  NAMING_HAS_ADMIN=$has_admin
  return $viol
}
