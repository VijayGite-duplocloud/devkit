# Sourced by scripts/* — resolves BASE_URL + TOKEN from an env file per DUPLO_TARGET (local|remote).
# Overridable: real env vars win (DUPLO_BASE forces the URL; DUPLO_TARGET/DUPLO_HOST/DUPLO_TOKEN/
# DUPLO_ADMIN_TOKEN may all come straight from the environment — e.g. CI secrets — with no file at all).
# The env file is `.env` in the caller's cwd (the repo root) by default; set DUPLO_ENV_FILE=<path> to point
# elsewhere (e.g. your own repo's config when the dev-kit scripts run from a subdir).
# `|| true` so a missing var yields empty instead of a pipefail exit under the callers' `set -euo pipefail`
# (e.g. DUPLO_TARGET is absent after `./run.sh --reset`, and is optional — it defaults to local below).
_ENV_FILE="${DUPLO_ENV_FILE:-.env}"
_envv() { grep -E "^$1=" "$_ENV_FILE" 2>/dev/null | head -1 | cut -d= -f2- || true; }
_TARGET="${DUPLO_TARGET:-$(_envv DUPLO_TARGET)}"
# In-platform tickets export DUPLO_HOST + DUPLO_TOKEN (and no .env, no DUPLO_TARGET) — that pair IS the
# remote target, so default to it. An explicit DUPLO_TARGET (env or .env) still wins.
if [ -z "$_TARGET" ] && [ -n "${DUPLO_HOST:-}" ] && [ -n "${DUPLO_TOKEN:-}" ]; then _TARGET=remote; fi
_TARGET="${_TARGET:-local}"
# The register-* scripts are local-only: they create the agent, LLM models and the System model mapping, which
# only the local dev-kit stack owns. A remote platform manages its own, so refuse rather than overwrite them.
# Checks the target, not the URL: an explicit DUPLO_BASE is trusted.
require_local_target() { # $1 = calling script name
  [ "$_TARGET" = remote ] || return 0   # same test as the resolver below: anything but "remote" is local
  echo "$1 configures the local dev-kit stack only, but DUPLO_TARGET resolves to '$_TARGET'." >&2
  echo "Remote platforms manage their own agents, LLM models and model mappings." >&2
  exit 1
}
# A local-only caller sets _LOCAL_ONLY=<script name> before sourcing this file, so a remote target is refused
# before the host/token checks below: their advice (set DUPLO_HOST) would only lead to this same refusal.
[ -z "${_LOCAL_ONLY:-}" ] || require_local_target "$_LOCAL_ONLY"
if [ "$_TARGET" = remote ]; then
  BASE_URL="${DUPLO_BASE:-${DUPLO_HOST:-$(_envv DUPLO_HOST)}}"
  TOKEN="${DUPLO_TOKEN:-$(_envv DUPLO_TOKEN)}"
  [ -n "$BASE_URL" ] || { echo "DUPLO_TARGET=remote but DUPLO_HOST is unset in .env." >&2; exit 1; }
  [ -n "$TOKEN" ]    || { echo "DUPLO_TARGET=remote but DUPLO_TOKEN is unset in .env." >&2; exit 1; }
else
  _PORT="$(_envv STUDIO_PORT)"
  BASE_URL="${DUPLO_BASE:-http://localhost:${_PORT:-60021}}"
  TOKEN="${DUPLO_ADMIN_TOKEN:-$(_envv DUPLO_ADMIN_TOKEN)}"
fi

# ── agent-named API routes, with a fallback for platforms that predate them ────────────────────────────────────
# The platform serves each agent endpoint under its agent name AND under its original "extension" name (same
# handler, same auth). Platforms that predate the agent names serve only the original ones. The route families:
#
#   variable             agent name              original name
#   AGENT_API_ADMIN      admin/agents            admin/extensions
#   AGENT_API_REGISTRY   admin/agent-registry    admin/extension-registry
#   AGENT_API_PUBLIC     agent-studio            extensions            (sdk-version, sdk-bundle, ui-manifest, ...)
#
# agent_routes_init sets the three variables (paths below /v1/aiservicedesk/) for $BASE_URL. Call it once, in the
# main shell and not inside $(...), after BASE_URL and TOKEN are known. It probes the platform with
# GET agent-studio/sdk-version: the agent names are in use only when the route demonstrably exists, which is a 2xx
# whose body is the sdk-version JSON (a proxy's catch-all page is not), or a 401/403 (only a real route answers
# those). Everything else (404 from a platform that predates the agent names, platform unreachable, 5xx, any other
# answer) uses the original names, because every platform serves those.
# DUPLO_AGENT_ROUTES=agent|legacy skips the probe.
agent_routes_init() {
  local style="${DUPLO_AGENT_ROUTES:-}" resp code body auth=()
  case "$style" in agent|legacy) ;; *) style="" ;; esac
  if [ -z "$style" ]; then
    [ -z "${TOKEN:-}" ] || auth=(-H "Authorization: Bearer $TOKEN")
    resp="$(curl -sSL -m 10 -w '\n%{http_code}' ${auth[@]+"${auth[@]}"} \
      "${BASE_URL%/}/v1/aiservicedesk/agent-studio/sdk-version" 2>/dev/null)" || resp=$'\n000'
    code="${resp##*$'\n'}"; body="${resp%$'\n'*}"
    case "$code" in
      2??) case "$body" in *'"version"'*|*'"Version"'*) style=agent ;; *) style=legacy ;; esac ;;
      401|403) style=agent ;;
      *) style=legacy ;;
    esac
  fi
  if [ "$style" = agent ]; then
    AGENT_API_ADMIN=admin/agents; AGENT_API_REGISTRY=admin/agent-registry; AGENT_API_PUBLIC=agent-studio
  else
    AGENT_API_ADMIN=admin/extensions; AGENT_API_REGISTRY=admin/extension-registry; AGENT_API_PUBLIC=extensions
  fi
}
