#!/usr/bin/env bash
# Build an agent into <dir>/dist/agent.zip, against the locally-running platform's SDK feed.
# Mirrors the duplo-extension-dev skill (fetch SDK → dotnet publish → npm build → zip).
#
# The build runs inside the builder container (.NET SDK 10 + Node 22) so Docker Compose is the only
# prerequisite. Pass --native, or set DUPLO_BUILD_NATIVE=1, to use a toolchain you installed yourself.
# A build already running inside a container (e.g. the agent's) stays native automatically — see
# scripts/_builder.sh.
#
# <extension-dir> must be INSIDE this checkout (no absolute path, no ../): only the checkout is mounted
# into the build container, so anything outside it does not exist in there. `--native` has no such limit
# and takes a path anywhere on disk.
#
# Usage: ./scripts/build-extension.sh [--native] [--validate-only] <extension-dir>   # e.g. ./extension or samples/helloworld
# --validate-only runs just the manifest/naming gate (no SDK fetch, no builder, no build) and exits.
set -euo pipefail
# Byte-wise text handling for every step and child, as in the builder container. A macOS shell's UTF-8 locale makes
# BSD grep miss AdminResourcesController in the SDK's DLL bytes (a false "host SDK has no AdminResourcesController"
# on --native), and makes awk and sed abort on a source file with a non-UTF-8 byte.
export LC_ALL=C
# _builder.sh is sourced before the cd so the license path and the ArmDot directory resolve against the caller's
# directory, not the repo root. It defines functions only, and builder_dispatch (below) is what needs _target.sh
# sourced first.
# shellcheck source=scripts/_builder.sh
source "$(dirname "$0")/_builder.sh"  # → native, or re-launch this build in the builder container
builder_resolve_license || exit 1
# An empty DUPLO_ARMDOT_DIR is left for builder_dispatch, which reads .env first and refuses it there if still unset.
[ -z "${DUPLO_ARMDOT_DIR:-}" ] || builder_resolve_armdot_dir || exit 1
cd "$(dirname "$0")/.."

# Strip --native before the positional arg is read, so it works in either order.
VALIDATE_ONLY=0
for a in "$@"; do shift; case "$a" in --native) DUPLO_BUILD_NATIVE=1 ;; --validate-only) VALIDATE_ONLY=1 ;; *) set -- "$@" "$a" ;; esac; done

DIR="${1:?usage: build-extension.sh [--native] [--validate-only] <extension-dir>}"
DIR="${DIR%/}"
# shellcheck source=scripts/_naming.sh
source "$(dirname "$0")/_naming.sh"      # → naming_gate, the agent naming rules (needed by --validate-only too)
if [ "$VALIDATE_ONLY" != 1 ]; then
  # shellcheck source=scripts/_target.sh
  source "$(dirname "$0")/_target.sh"   # → BASE_URL (+ TOKEN) from .env / env per DUPLO_TARGET
  # shellcheck source=scripts/_sdk_digest.sh
  source "$(dirname "$0")/_sdk_digest.sh"  # → sdk_digest, stamped into the bundle manifest beside sdkVersion
  BASE_URL="${BASE_URL%/}"               # tolerate a trailing slash in DUPLO_HOST (avoids // in URLs)
fi
[ -f "$DIR/manifest.json" ] || { echo "No manifest.json in $DIR" >&2; exit 1; }

# Delegates to the builder container unless we're already native (see the header). Never returns in
# the container case. --validate-only skips the container and runs the naming gate below on this host, so
# it needs jq here; without it the gate would report every manifest as invalid JSON.
if [ "$VALIDATE_ONLY" = 1 ]; then
  command -v jq >/dev/null 2>&1 || { echo "ERROR: --validate-only runs the naming gate on this host and needs jq, which is not installed." >&2; exit 1; }
else
  builder_dispatch scripts/build-extension.sh "$DIR"
fi

# From here down the toolchain is present: builder_dispatch guarantees it for a build, and --validate-only has
# just checked for the one tool it uses.

# Naming gate — enforce the canonical convention BEFORE building (fails fast, no network needed). See
# scripts/_naming.sh and .claude/skills/duplo-extension-dev/reference/00-naming.md
echo "==> Validating extension naming (reference/00-naming.md)"
MANIFEST="$DIR/manifest.json"
if ! naming_gate "$DIR" "$MANIFEST"; then
  echo "ERROR: agent naming validation failed — fix the ✗ items above (reference/00-naming.md)." >&2
  exit 1
fi
echo "    naming OK"

# Secret-field gate — heuristic, NOT exhaustive (see reference/23-secrets.md). A `string`/`string?`
# property whose name looks like a password/token/key and carries no [SecretValue] attribute within the
# few lines above it fails the build — the awk below only matches `\[SecretValue`, so a property carrying
# ONLY [AgentSecretValue] (no [SecretValue]) still fails this gate too. That's deliberate, not a bug: such
# a field would still leak in full in every GET/List/Create/Update/PATCH response, which [AgentSecretValue]
# alone does nothing to prevent. This catches the common case — a field added without ever reading
# 23-secrets.md — not every shape a secret can take: it does not see fields renamed
# away from these keywords, secrets stuffed into AdditionalCustomSpec/ExtraConfigs (untyped — no attribute
# is possible there regardless), or non-string secret types. A false positive (e.g. a non-secret field that
# happens to contain "secret", like a resource ARN) is silenced with a same-block comment:
#   // secret-field-exception: <reason this field is not actually sensitive>
echo "==> Checking for un-attributed secret-looking fields (reference/23-secrets.md)"
if [ -d "$DIR/backend" ]; then
  cs_files=$(find "$DIR/backend" -name '*.cs' -not -path '*/obj/*' -not -path '*/bin/*' -not -path '*/sdk-packages/*' -not -path '*/_sdkbaseline/*')
  if [ -n "$cs_files" ]; then
    secret_lint_out=$(awk '
      { lines[FILENAME, FNR] = $0 }
      /^[[:space:]]*public[[:space:]]+string\??[[:space:]]+[A-Za-z0-9_]+[[:space:]]*\{[[:space:]]*get;[[:space:]]*set;/ {
        name = $0
        sub(/.*public[[:space:]]+string\??[[:space:]]+/, "", name)
        sub(/[[:space:]]*\{.*/, "", name)
        lname = tolower(name)
        if (lname ~ /password|secret|token|apikey|api_key|credential|passphrase|privatekey|accesskey/) {
          covered = 0
          start = (FNR - 6 < 1 ? 1 : FNR - 6)
          for (i = start; i <= FNR; i++) {
            if (lines[FILENAME, i] ~ /\[SecretValue/ || lines[FILENAME, i] ~ /secret-field-exception:/) { covered = 1; break }
          }
          if (!covered) {
            printf "  ✗ %s:%d: property \"%s\" looks like a secret but has no [SecretValue] attribute (or a // secret-field-exception: comment) nearby\n", FILENAME, FNR, name
            viol = 1
          }
        }
      }
      END { exit (viol ? 1 : 0) }
    ' $cs_files) || { echo "$secret_lint_out" >&2; echo "ERROR: un-attributed secret-looking field(s) — fix with [SecretValue] (reference/23-secrets.md) or a // secret-field-exception: comment." >&2; exit 1; }
  fi
fi
echo "    secret-field check OK"

# Agent-spec-decrypt gate (reference/23-secrets.md) — same heuristic spirit as the check above, but for a
# different failure mode: a [AgentSecretValue] property whose backend ALSO does its own at-rest encryption
# (calls .EncryptAsync( anywhere) needs a GetExpandedSpecForAgentAsync override that decrypts BEFORE the
# host's generic [AgentSecretValue] redaction runs — otherwise the sibling shared/<subtype>.secrets.json
# file a skill reads with jq ends up holding the same useless ciphertext Mongo has. This is not
# hypothetical: it's the exact bug samples/secret-field shipped with before this check existed. The
# first-party AWSRdsInstance/AWSRdsCluster/AWSElastiCache DevOps resources do NOT need this override —
# confirmed they restore plaintext in OnPostCreateAsync/OnPostUpdateAsync specifically so the agent-spec
# serializer already sees a decrypted entity; don't "fix" them to add one. This check can only confirm the
# override EXISTS, not that it's implemented correctly (e.g. that it restores the ciphertext in a
# `finally`), nor whether this resource's hooks even need one at all (see 23-secrets.md's two entity-hook
# patterns) — see 23-secrets.md's verification checklist for the rest. A false positive (this resource
# restores plaintext after every write instead, so the override would be redundant) is silenced the same
# way as the check above:
#   // agent-secret-spec-exception: <reason this resource doesn't need the override>
#
# NOTE for later: if the host's RedactAgentSpecSecrets is ever changed to auto-decrypt generically (using
# the now-bridged IMongoEncryptionProvider), this override becomes optional rather than required — loosen
# or retire this check at that point instead of forcing a now-redundant override on every extension.
echo "==> Checking AgentSecretValue + at-rest encryption has a decrypting GetExpandedSpecForAgentAsync override (reference/23-secrets.md)"
if [ -n "${cs_files:-}" ]; then
  # `|| true`: under `set -o pipefail`, `grep -l ... | head -1` reports grep's own exit status (1) when
  # nothing matches — the ordinary, expected case for most extensions (no AgentSecretValue at all). Without
  # the guard, `set -e` kills the whole build right here, silently, before this check ever gets to decide
  # whether anything is actually wrong.
  has_agent_secret=$(grep -l '\[AgentSecretValue\]' $cs_files 2>/dev/null | head -1 || true)
  has_own_encryption=$(grep -l '\.EncryptAsync(' $cs_files 2>/dev/null | head -1 || true)
  if [ -n "$has_agent_secret" ] && [ -n "$has_own_encryption" ]; then
    has_override=$(grep -l 'override.*GetExpandedSpecForAgentAsync\|agent-secret-spec-exception:' $cs_files 2>/dev/null | head -1 || true)
    if [ -z "$has_override" ]; then
      echo "  ✗ $has_agent_secret: [AgentSecretValue] + at-rest encryption (EncryptAsync in $has_own_encryption)," >&2
      echo "    but no GetExpandedSpecForAgentAsync override found anywhere in the backend." >&2
      echo "    The sibling shared/<subtype>.secrets.json file would contain ciphertext, not a usable value." >&2
      echo "ERROR: see reference/23-secrets.md's 'agent-spec serializer override' section, or add a" >&2
      echo "       // agent-secret-spec-exception: <reason> comment if this resource genuinely doesn't need it." >&2
      exit 1
    fi
  fi
fi
echo "    agent-spec decrypt check OK"
[ "$VALIDATE_ONLY" != 1 ] || exit 0

# --- Which SDKs to build against. ----------------------------------------------------------------------------
# Empty (the default) keeps today's single build from the running host's SDK, stamped with its digest, at
# dist/agent.zip. A non-empty DUPLO_SDK_VERSIONS (one per line, or comma-separated) builds one bundle per
# version, each restored from the package feed (nuget.config's nuget.org source) rather than a host, so no
# DUPLO_HOST is needed to build. Each goes to dist/sdk-<version>/agent.zip, which is what the release action
# walks. The release action hands the list over one per line, so a repository variable holds that form too.
SDK_VERSIONS=()
for v in $(printf '%s' "${DUPLO_SDK_VERSIONS:-}" | tr ',' ' '); do
  [ -n "$v" ] && SDK_VERSIONS+=("$v")
done

# The SDK's reference assemblies fix the runtime an extension has to target: 1.2.0 moved the host to .NET 10, and an
# assembly built for net10.0 does not load on a .NET 8 host, while one built for net8.0 loads on both. The target
# framework therefore follows the SDK version rather than the csproj, so one checkout builds for whichever host it
# points at, and the installer, which matches a build to a host by SDK version, only ever hands a host a build it
# can load. A prerelease suffix is ignored, and the parts compare as numbers, so 1.10 sorts after 1.2.
target_framework_for() {
  local v="${1%%-*}" major minor
  major="${v%%.*}"; minor="${v#*.}"; minor="${minor%%.*}"
  if [ "${major:-0}" -gt 1 ] 2>/dev/null || { [ "${major:-0}" -eq 1 ] && [ "${minor:-0}" -ge 2 ]; } 2>/dev/null; then
    echo net10.0
  else
    echo net8.0
  fi
}
# An older SDK cannot build a newer framework, and the failure it gives is a NETSDK error deep in the publish. The
# pinned toolchain image moves in a reviewed change, so a build that needs more than it ships says so up front.
require_dotnet_for() {
  local tfm="$1" sdk_ver="$2" need have
  need="${tfm#net}"; need="${need%%.*}"
  have="$(dotnet --version 2>/dev/null | cut -d. -f1)"
  if [ -n "$have" ] && [ "$have" -lt "$need" ] 2>/dev/null; then
    echo "ERROR: SDK $sdk_ver needs a $tfm build, which needs .NET SDK $need, and this toolchain is .NET SDK $have." >&2
    echo "       In the builder container, set BUILDER_IMAGE to a toolchain that ships .NET SDK $need, or build the one in" >&2
    echo "       build/Dockerfile.builder. With --native, install .NET SDK $need." >&2
    exit 1
  fi
}

CSPROJ=$(find "$DIR/backend" -maxdepth 1 -name '*.csproj' | head -1)
[ -n "$CSPROJ" ] || { echo "No .csproj under $DIR/backend" >&2; exit 1; }
# The nuget.config local SDK source resolves against backend/, so the directory has to exist even in feed mode
# (where it stays empty and restore falls through to nuget.org).
mkdir -p "$DIR/backend/sdk-packages"

# --- Frontend: built once and shared by every SDK bundle (it is SDK-independent). ----------------------------
echo "==> Building frontend"
# Strict install, matching the host portal. npm ci when a lock exists (deterministic), plain npm install only as
# the no-lock fallback. NEVER delete package-lock.json, and NOT `npm ci || npm install`: a failing ci must fail
# the build rather than silently fall back and rewrite the lock.
( cd "$DIR/frontend" \
  && if [ -f package-lock.json ]; then npm ci; else npm install; fi \
  && npm run build )
validate_header_action_exposes "$MANIFEST" "$DIR/frontend/dist/remoteEntry.json" \
  || { echo "ERROR: a frontend.headerActions expose is missing from the built remoteEntry.json." >&2; exit 1; }

# --- Obfuscation setup: once, SDK-independent (it depends only on ARMDOT_LICENSE_FILE_PATH). -----------------
# The baseline (built per version inside build_one) lives under backend/, inside the compile root. A copy left by
# a prior interrupted run, or by the previous version of a feed build, would dupe AssemblyInfo and fail the publish
# with CS0579, so purge it up-front, after each version's use, and on exit via the trap. ArmDot obfuscation of the
# extension's own assembly is on only when ARMDOT_LICENSE_FILE_PATH names a license. The import rides in through a
# Directory.Build.targets dropped beside the csproj for this build, so the extension's own project file never changes.
# The ArmDot build files themselves (props, targets, attributes and that template) are not in this repository: they
# are read from DUPLO_ARMDOT_DIR, which DuploCloud's release action fills from the private shared repository, and
# which a laptop build points at a checkout of it.
BASELINE="$DIR/backend/_sdkbaseline"
rm -rf "$BASELINE"
OBFUSCATE=0
OBFUSCATE_PROPS=(-p:DuploObfuscate=false)
OBF_TARGETS="$DIR/backend/Directory.Build.targets"
trap 'rm -rf "$BASELINE" 2>/dev/null || true' EXIT
# project_refs <csproj>: the projects it references, one absolute path per line. An Include is written with either
# separator and, when relative, is relative to the csproj's directory. The directory part is resolved on disk so a
# ../ segment compares against backend/ by location; one that does not exist is left as written for dotnet to report.
# The file is read as one line first, since an element with several attributes puts Include on its own line, and
# XML comments are dropped so a reference left commented out is not read. An Include that holds an MSBuild property,
# a wildcard or a list has no directory on disk as written, so it is printed as written, with no prefix, and the
# caller reads it as outside.
project_refs() {
  local csproj="$1" dir ref
  dir="$(cd "$(dirname "$csproj")" && pwd -P)"
  { tr '\n' ' ' < "$csproj" 2>/dev/null | sed -E 's/<!--([^-]|-[^-])*-->//g' \
      | grep -oE '<ProjectReference[^>]*Include=("[^"]+"|'"'"'[^'"'"']+'"'"')' || true; } \
    | sed -E 's/.*Include=["'"'"']([^"'"'"']+)["'"'"'].*/\1/' | tr '\\' '/' \
    | while IFS= read -r ref; do
        case "$ref" in
          *'$('*|*'*'*|*'?'*|*';'*) printf '%s\n' "$ref"; continue ;;
          /*) ;;
          *) ref="$dir/$ref" ;;
        esac
        [ -d "$(dirname "$ref")" ] && ref="$(cd "$(dirname "$ref")" && pwd -P)/$(basename "$ref")"
        printf '%s\n' "$ref"
      done
}
# targets_above <csproj>: the Directory.Build.targets MSBuild would import for it instead of the one dropped at
# backend/, if any: the nearest one from the project's own directory up to, but not including, backend/.
targets_above() {
  local d; d="$(dirname "$1")"
  while [ "$d" != "$BACKEND_ROOT" ] && [ "${d#"$BACKEND_ROOT"/}" != "$d" ]; do
    [ -f "$d/Directory.Build.targets" ] && { printf '%s\n' "$d/Directory.Build.targets"; return; }
    d="$(dirname "$d")"
  done
}
# check_refs <csproj>: walks its references and theirs, appending to $unprotected each one that would publish plain:
# a project outside backend/, or one inside whose own Directory.Build.targets replaces the dropped import. A project
# already walked is skipped, so a reference cycle ends the walk.
check_refs() {
  local from="$1" ref above
  case "$seen" in *"|$from|"*) return ;; esac
  seen="$seen|$from|"
  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    case "$ref" in
      "$BACKEND_ROOT"/*)
        above="$(targets_above "$ref")"
        if [ -n "$above" ]; then unprotected="$unprotected  $(basename "$from") -> $ref, which imports backend/${above#"$BACKEND_ROOT"/} instead"$'\n'
        else check_refs "$ref"; fi ;;
      *) unprotected="$unprotected  $(basename "$from") -> $ref"$'\n' ;;
    esac
  done < <(project_refs "$from")
}
if [ -n "${ARMDOT_LICENSE_FILE_PATH:-}" ]; then
  # Already absolute and checked by builder_resolve_armdot_dir at the top, before the cd.
  ARMDOT_DIR="${DUPLO_ARMDOT_DIR:-}"
  for f in ArmDot.Obfuscation.props ArmDot.Obfuscation.targets ArmDotObfuscationAssemblyInfo.cs Directory.Build.targets.template; do
    [ -n "$ARMDOT_DIR" ] && [ -f "$ARMDOT_DIR/$f" ] && continue
    echo "ERROR: ARMDOT_LICENSE_FILE_PATH is set, but DUPLO_ARMDOT_DIR does not name a directory holding the ArmDot build files" >&2
    echo "       (DUPLO_ARMDOT_DIR=${ARMDOT_DIR:-unset}, missing $f). They live under armdot/ in duplocloud-internal/.github:" >&2
    echo "       DuploCloud's release action fetches them, and a laptop build points DUPLO_ARMDOT_DIR at a checkout of them." >&2
    exit 1
  done
  ARMDOT_DIR="$(cd "$ARMDOT_DIR" && pwd -P)"
  ARMDOT_VERSION="$(sed -nE 's/.*<ArmDotEngineVersion>([^<]+)<.*/\1/p' "$ARMDOT_DIR/ArmDot.Obfuscation.props")"
  [ -n "$ARMDOT_VERSION" ] || { echo "ERROR: no ArmDotEngineVersion in $ARMDOT_DIR/ArmDot.Obfuscation.props" >&2; exit 1; }
  # Only a project that imports the targets file dropped below is obfuscated, so a referenced project outside backend/,
  # or one whose own Directory.Build.targets shadows the dropped file, publishes plain into a bundle whose manifest
  # says obfuscated. Refuse that rather than overclaim. Every reference reachable from the entry project is checked.
  BACKEND_ROOT="$(cd "$DIR/backend" && pwd -P)"
  unprotected=""; seen=""
  check_refs "$(cd "$(dirname "$CSPROJ")" && pwd -P)/$(basename "$CSPROJ")"
  if [ -n "$unprotected" ]; then
    echo "ERROR: a licensed build obfuscates only the projects under $DIR/backend/ that import its Directory.Build.targets," >&2
    echo "       and these references lead to projects that do not:" >&2
    printf '%s' "$unprotected" >&2
    echo "  Their assemblies would ship plain in a bundle stamped as obfuscated. Move each project into its own folder" >&2
    echo "  under backend/, add that folder to the entry project's DefaultItemExcludes so its sources are not compiled" >&2
    echo "  twice, and keep no Directory.Build.targets between it and backend/. Or unset ARMDOT_LICENSE_FILE_PATH to" >&2
    echo "  build without obfuscation." >&2
    exit 1
  fi
  # A file identical to the template is this script's own leftover from a killed build, so it is replaced. Anything
  # else is the extension's own and is never overwritten.
  if [ -e "$OBF_TARGETS" ] && ! cmp -s "$ARMDOT_DIR/Directory.Build.targets.template" "$OBF_TARGETS"; then
    echo "ERROR: $OBF_TARGETS already exists. The obfuscation import is dropped there for the build," >&2
    echo "       so move the extension's own targets into its csproj first." >&2
    exit 1
  fi
  trap 'rm -rf "$BASELINE" 2>/dev/null || true; rm -f "$OBF_TARGETS"' EXIT
  cp "$ARMDOT_DIR/Directory.Build.targets.template" "$OBF_TARGETS"
  OBFUSCATE=1
  OBFUSCATE_PROPS=(-p:DuploObfuscate=true -p:ArmDotLicenseFile="$ARMDOT_LICENSE_FILE_PATH" -p:DuploDevkitBuildDir="$ARMDOT_DIR/")
fi

# build_one <sdk-version> <sdk-digest> <out-dir>: publish the backend against one SDK version (obfuscated when a
# license is set), compute the host-provided assembly set for that version, and assemble <out-dir>/agent.zip
# with the shared frontend. The SDK is resolved through nuget.config: the host bundle under backend/sdk-packages
# in host mode, else nuget.org. An empty digest is omitted from the manifest; nothing consumes sdkDigest, and a
# feed build has no host bundle to fingerprint.
build_one() {
  local sdk_ver="$1" sdk_digest="$2" out="$3"
  # The backend publish runs from backend/, so its -o has to be absolute, not relative to the repo root.
  case "$out" in /*) ;; *) out="$PWD/$out" ;; esac
  rm -rf "$out"; mkdir -p "$out"

  local tfm; tfm="$(target_framework_for "$sdk_ver")"
  echo "    [$sdk_ver] target framework: $tfm"
  require_dotnet_for "$tfm" "$sdk_ver"

  [ "$OBFUSCATE" = 1 ] && echo "==> [$sdk_ver] Obfuscating the extension assembly with ArmDot $ARMDOT_VERSION"
  echo "==> [$sdk_ver] Building backend ($(basename "$CSPROJ"))"
  # The framework is passed as a property so no csproj changes when the host moves. A property given to dotnet publish
  # does not reach the restore it runs first, which then resolves the csproj's own framework and the publish fails
  # with NETSDK1005, so restore runs on its own with the same properties and publish skips its own. The obfuscation
  # properties go to the restore too: they are what makes Directory.Build.targets import the ArmDot packages, and a
  # publish that skips its own restore can only load what the restore resolved.
  ( cd "$DIR/backend" && dotnet restore "$(basename "$CSPROJ")" -p:TargetFramework="$tfm" -p:DuploSdkVersion="$sdk_ver" \
      "${OBFUSCATE_PROPS[@]}" \
      && dotnet publish "$(basename "$CSPROJ")" --no-restore -c Release -o "$out/backend" -p:TargetFramework="$tfm" \
           -p:DuploSdkVersion="$sdk_ver" "${OBFUSCATE_PROPS[@]}" )

  # The extension is hot-loaded into a child AssemblyLoadContext that serves the whole SDK closure from the host's
  # Default context, so those DLLs must not ship in the bundle (they only bloat it past the ingress limit). Compute
  # the host-provided set by publishing a project that references only the SDK meta-package against the same feed.
  echo "==> [$sdk_ver] Computing host-provided assembly set"
  rm -rf "$BASELINE"; mkdir -p "$BASELINE"
  cat > "$BASELINE/_sdkbaseline.csproj" <<CSPROJ_EOF
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>$tfm</TargetFramework>
    <UseAppHost>false</UseAppHost>
  </PropertyGroup>
  <ItemGroup>
    <FrameworkReference Include="Microsoft.AspNetCore.App" />
    <PackageReference Include="Duplocloud.AiHelpdesk.Sdk" Version="[$sdk_ver]" />
  </ItemGroup>
</Project>
CSPROJ_EOF
  echo 'namespace _SdkBaseline; internal sealed class _ {}' > "$BASELINE/_.cs"
  # Never obfuscated: the baseline only lists what the host provides. It sits under backend/, so the dropped
  # Directory.Build.targets reaches it unless told otherwise.
  if ! ( cd "$BASELINE" && dotnet publish _sdkbaseline.csproj -c Release -o ./out -p:DuploSdkVersion="$sdk_ver" \
           -p:DuploObfuscate=false ) > "$BASELINE/publish.log" 2>&1; then
    echo "ERROR: [$sdk_ver] failed to compute the host-provided SDK closure (baseline publish):" >&2
    tail -20 "$BASELINE/publish.log" >&2
    return 1
  fi
  local provided; provided=$(mktemp)
  ( cd "$BASELINE/out" && ls -1 ./*.dll 2>/dev/null | sed 's|^\./||' ) | sort -u > "$provided"
  echo "    host provides $(wc -l < "$provided" | tr -d ' ') assemblies (excluded from the bundle)"

  echo "==> [$sdk_ver] Assembling bundle"
  local pkg="$out/pkg"
  rm -rf "$pkg"; mkdir -p "$pkg/backend" "$pkg/fe" "$pkg/skills"
  # Stamp the real SDK version and digest, the obfuscation marker, and the id/version-derived paths the loader
  # reads (backend.assemblyDir and skills[].folder), computed here so they never drift from id+version.
  jq --arg v "$sdk_ver" --arg d "$sdk_digest" --arg ob "$([ "$OBFUSCATE" = 1 ] && echo "$ARMDOT_VERSION")" '
      .sdkVersion = $v
    | if $d != "" then .sdkDigest = $d else del(.sdkDigest) end
    | if $ob != "" then .obfuscation = {tool: "armdot", version: $ob} else del(.obfuscation) end
    | .backend.assemblyDir = (.id + "/" + .version + "/backend")
    | .id as $i | .version as $r
    | if (.skills | type) == "array" then
        .skills = [ .skills[]
          | if ((.folder | split("/") | length) > 2)
            then .folder = ($i + "/" + $r + "/" + (.folder | split("/") | .[2:] | join("/")))
            else . end ]
      else . end
  ' "$MANIFEST" > "$pkg/manifest.json"

  # Ship only backend assemblies the host does NOT provide, plus each kept DLL's sidecars.
  local kept=0 dropped=0 f base stem side
  shopt -s nullglob
  for f in "$out"/backend/*.dll; do
    base=$(basename "$f")
    if grep -qxF "$base" "$provided"; then dropped=$((dropped+1)); continue; fi
    cp "$f" "$pkg/backend/"; kept=$((kept+1))
    stem="${base%.dll}"
    for side in "$stem.pdb" "$stem.deps.json" "$stem.runtimeconfig.json"; do
      [ -f "$out/backend/$side" ] && cp "$out/backend/$side" "$pkg/backend/"
    done
  done
  shopt -u nullglob
  rm -f "$provided"; rm -rf "$BASELINE"
  [ "$kept" -gt 0 ] || { echo "ERROR: [$sdk_ver] nothing left to ship after excluding host-provided assemblies (the extension's own DLL was treated as host-provided)." >&2; return 1; }
  echo "    backend: shipped $kept assembly file(s), dropped $dropped host-provided"
  if [ -d "$pkg/backend/runtimes" ]; then
    echo "    WARNING: [$sdk_ver] native runtimes/ present in the bundle backend/ — the host usually provides these." >&2
  fi

  cp -r "$DIR/frontend/dist/." "$pkg/fe/"
  [ -d "$DIR/skills" ] && cp -r "$DIR/skills/." "$pkg/skills/"
  [ -d "$DIR/resources-frontend-templates" ] && cp -r "$DIR/resources-frontend-templates" "$pkg/resources-frontend-templates"
  # Replace, don't append: zip updates in place, so a stale archive would keep entries no longer in $pkg.
  rm -f "$out/agent.zip"
  ( cd "$pkg" && zip -rq "$out/agent.zip" . )
  echo "==> [$sdk_ver] Done: $out/agent.zip"
  du -sh "$pkg/backend" "$pkg/fe" "$out/agent.zip" 2>/dev/null | sed 's/^/    /'
}

if [ "${#SDK_VERSIONS[@]}" -eq 0 ]; then
  # Host mode (unchanged behaviour): fetch the running host's SDK, stamp its digest, write dist/agent.zip.
  echo "==> Fetching SDK feed from $BASE_URL"
  auth=()
  [ -n "${TOKEN:-}" ] && auth=(-H "Authorization: Bearer $TOKEN")
  agent_routes_init   # → AGENT_API_PUBLIC: agent-studio, or extensions on an older platform
  # Capture the response first (don't pipe to jq) so a non-JSON body gives a clear error. No -f: the body + status
  # are the diagnostic. -L follows http->https redirects.
  SDK_CODE=$(curl -sSL -m 30 -o /tmp/sdk-version-resp.$$ -w '%{http_code}' "${auth[@]}" \
    "$BASE_URL/v1/aiservicedesk/$AGENT_API_PUBLIC/sdk-version" 2>/dev/null || echo 000)
  SDK_RESP=$(cat /tmp/sdk-version-resp.$$ 2>/dev/null || true); rm -f /tmp/sdk-version-resp.$$
  SDK_VER=$(printf '%s' "$SDK_RESP" | jq -r '.version // empty' 2>/dev/null || true)
  if [ -z "$SDK_VER" ]; then
    echo "ERROR: could not read the host SDK version from $BASE_URL/v1/aiservicedesk/$AGENT_API_PUBLIC/sdk-version" >&2
    echo "       HTTP $SDK_CODE — response (first 300 chars): $(printf '%s' "$SDK_RESP" | tr -d '\r' | head -c 300)" >&2
    echo "       Check DUPLO_HOST is the DuploCloud AI studio base URL (serving /v1/aiservicedesk), is reachable," >&2
    echo "       has no trailing path, and that TOKEN is set. To build without a host, set DUPLO_SDK_VERSIONS." >&2
    exit 1
  fi
  echo "    host SDK version: $SDK_VER"
  curl -fsSL -m 120 "${auth[@]}" "$BASE_URL/v1/aiservicedesk/$AGENT_API_PUBLIC/sdk-bundle" -o "$DIR/dist-sdk.zip" \
    || { echo "ERROR: failed to download the SDK bundle from $BASE_URL/v1/aiservicedesk/$AGENT_API_PUBLIC/sdk-bundle" >&2; exit 1; }
  unzip -oq "$DIR/dist-sdk.zip" -d "$DIR/backend/sdk-packages" \
    || { echo "ERROR: SDK bundle is not a valid zip — got $(file -b "$DIR/dist-sdk.zip" 2>/dev/null). Check DUPLO_HOST." >&2; exit 1; }
  # Digest a fresh extraction, not sdk-packages/, which accumulates packages from earlier builds.
  SDK_FEED="$(mktemp -d)"
  unzip -oq "$DIR/dist-sdk.zip" -d "$SDK_FEED"
  SDK_DIGEST="$(sdk_digest "$SDK_FEED")" || { rm -rf "$SDK_FEED"; echo "ERROR: the SDK bundle from $BASE_URL is empty." >&2; exit 1; }
  # Admin scope needs a host SDK that ships AdminResourcesController. Probe for the type rather than compare
  # version numbers: the loader pins an extension to exactly the version the host reports, so a minimum-version
  # check says nothing about whether the feature is there. (Whole-archive unzip -p: path globs are not portable.
  # Not grep -q: it would stop reading early, SIGPIPE unzip, and pipefail would report a miss.)
  if [ "${NAMING_HAS_ADMIN:-0}" = 1 ]; then
    found=0
    for n in "$SDK_FEED"/Duplo.Ai.DataManagement.*.nupkg; do
      [ -f "$n" ] && unzip -p "$n" 2>/dev/null | grep -a 'AdminResourcesController' >/dev/null && found=1
    done
    [ "$found" = 1 ] || { rm -rf "$SDK_FEED"; echo "ERROR: the host SDK ($SDK_VER) has no AdminResourcesController — this host cannot load admin-scoped extensions (reference/21-admin-resources.md)." >&2; exit 1; }
    echo "    host SDK supports admin-scoped resources"
  fi
  rm -rf "$SDK_FEED" "$DIR/dist-sdk.zip"
  echo "    host SDK digest: $SDK_DIGEST"

  build_one "$SDK_VER" "$SDK_DIGEST" "$DIR/dist"
else
  # Feed mode: one bundle per listed SDK version, restored from nuget.org (nuget.config), no host needed. The
  # admin-scope probe above is host-mode only, since here the owner names the SDK versions to compile against.
  echo "==> Building ${#SDK_VERSIONS[@]} bundle(s) from the SDK feed: ${SDK_VERSIONS[*]}"
  # Start from an empty dist/, as build_one does in host mode, so a host bundle or a per-version bundle from a
  # version no longer listed cannot survive and be deployed by deploy-all.sh.
  rm -rf "$DIR/dist"
  for v in "${SDK_VERSIONS[@]}"; do
    build_one "$v" "" "$DIR/dist/sdk-$v"
  done
fi
