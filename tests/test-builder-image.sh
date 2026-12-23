#!/usr/bin/env bash
# Tests for builder_resolve_image in scripts/_builder.sh — which toolchain image a build runs in.
# Uses a stub `docker` on PATH and a throwaway .env; never pulls. Usage: ./tests/test-builder-image.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

PASS=0; FAIL=0
t()   { printf '  %s … ' "$1"; }
ok()  { echo "ok"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"; printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/bin/docker"; chmod +x "$TMP/bin/docker"
export PATH="$TMP/bin:$PATH"

# Stand-in for _target.sh's .env reader, pointed at a temp file.
ENV="$TMP/.env"; : > "$ENV"
_envv() { grep -E "^$1=" "$ENV" 2>/dev/null | head -1 | cut -d= -f2- || true; }

. ./scripts/_builder.sh || { echo "scripts/_builder.sh not found"; exit 1; }
# builder_dispatch resolves RUNTIME before it ever calls builder_resolve_image. Calling the resolver directly
# skips that, so point it at the stub here.
RUNTIME=docker

resolve() { ( unset BUILDER_IMAGE BUILDER_TAG BUILDER_PULL; eval "$1"; builder_resolve_image >/dev/null 2>&1; echo "$BUILDER_IMAGE" ); }

echo "builder image:"

t "defaults to the digest-pinned toolchain image"
: > "$ENV"; got="$(resolve :)"
if [[ "$got" =~ ^quay\.io/duplocloud/duplo-extension-builder@sha256:[0-9a-f]{64}$ ]]; then ok; else bad "$got"; fi

t "docker-compose.yml falls back to the same pinned image"
: > "$ENV"; got="$(resolve :)"
if grep -qF -- "\${BUILDER_IMAGE:-$got}" docker-compose.yml; then ok; else bad "compose does not default to $got"; fi

t "BUILDER_TAG in .env still selects a tag"
printf 'BUILDER_TAG=1.2.3\n' > "$ENV"; got="$(resolve :)"
if [ "$got" = "quay.io/duplocloud/duplo-extension-builder:1.2.3" ]; then ok; else bad "$got"; fi

t "BUILDER_TAG=latest, left over in an older .env, still takes the pinned image"
: > "$ENV"; pinned="$(resolve :)"
printf 'BUILDER_TAG=latest\n' > "$ENV"; got="$(resolve :)"
if [ "$got" = "$pinned" ]; then ok; else bad "$got"; fi

t "build/Dockerfile.builder builds the toolchain on the .NET 10 SDK image"
if grep -qE '^FROM mcr\.microsoft\.com/dotnet/sdk:10\.0' build/Dockerfile.builder; then ok; else bad "$(grep -n '^FROM' build/Dockerfile.builder | tr '\n' ' ')"; fi

t "build/Dockerfile.builder copies the .NET 8 shared runtime in by digest, for ArmDot on a net8.0 bundle"
if grep -qE '^FROM mcr\.microsoft\.com/dotnet/aspnet:8\.0[^ ]*@sha256:[0-9a-f]{64} AS net8$' build/Dockerfile.builder \
    && grep -qE '^COPY --from=net8 /usr/share/dotnet/shared/Microsoft\.NETCore\.App /usr/share/dotnet/shared/Microsoft\.NETCore\.App$' build/Dockerfile.builder \
    && grep -qE '^COPY --from=net8 /usr/share/dotnet/shared/Microsoft\.AspNetCore\.App /usr/share/dotnet/shared/Microsoft\.AspNetCore\.App$' build/Dockerfile.builder; then ok
else bad "$(grep -nE 'net8' build/Dockerfile.builder | tr '\n' ' ')"; fi

t "build/Dockerfile.builder pre-creates both CLI home directories, which the .NET 10 first run needs"
if grep -qE 'mkdir -p /tmp/build-home /tmp/dotnet-home' build/Dockerfile.builder \
    && grep -qE 'chmod 1777 /tmp/build-home /tmp/dotnet-home' build/Dockerfile.builder; then ok; else bad "Dockerfile.builder"; fi

t "BUILDER_IMAGE in the environment still replaces the image outright"
: > "$ENV"; got="$(resolve 'export BUILDER_IMAGE=example.com/mine:1')"
if [ "$got" = "example.com/mine:1" ]; then ok; else bad "$got"; fi

echo
echo "dispatch with a RUNTIME that this environment lacks (.env is bind-mounted into the builder):"

# builder_dispatch is run in a subshell because its error paths `exit`. Everything it consults is pinned:
#   - PATH is a stub toolchain plus a copy of /usr/bin and /bin with every supported runtime CLI left out.
#     Those dirs are where docker and podman normally live on Linux, so PATH="…:/usr/bin:/bin" alone
#     would let a real one through and make "named but missing" depend on the machine.
#   - _RUNTIME_ENV_FILE is the temp .env. runtime_requested / runtime_resolve read that, not _envv, and
#     _runtime.sh set it from the repo's real .env when it was sourced above.
#   - runtime_detect and builder_probe_runtime are stubbed to "nothing", so no daemon is ever contacted
#     and the container path (which would resolve and pull the builder image) is unreachable.
#   - builder_probe_in_container is faked, as there is no real container to be in.
#   - ArmDot / DUPLO_BASE from the caller's shell are cleared: with a license set, dispatch exits on the
#     ArmDot checks before it reaches the code under test.
mkdir -p "$TMP/tc" "$TMP/sys"
for x in "${_BUILDER_TOOLS[@]}"; do printf '#!/bin/sh\nexit 0\n' > "$TMP/tc/$x"; chmod +x "$TMP/tc/$x"; done
for d in /bin /usr/bin; do
  for f in "$d"/*; do
    b="${f##*/}"; skip=0
    for r in "${_RUNTIME_SUPPORTED[@]}"; do [ "$b" = "$r" ] && skip=1; done
    [ "$skip" = 1 ] || [ -e "$TMP/sys/$b" ] || ln -s "$f" "$TMP/sys/$b"
  done
done
dispatch() { ( PATH="$TMP/tc:$TMP/sys"; _RUNTIME_ENV_FILE="$ENV"
               unset RUNTIME _RUNTIME_RESOLVED DUPLO_BUILD_NATIVE ARMDOT_LICENSE_FILE_PATH DUPLO_ARMDOT_DIR DUPLO_BASE
               eval "$1"
               runtime_detect()             { printf ''; }
               builder_probe_runtime()      { echo 0; }
               builder_probe_in_container() { echo "$INCONT"; }
               out="$( ( builder_dispatch scripts/build-extension.sh x ) 2>&1 >/dev/null )"; rc=$?
               printf '%s|%s' "$rc" "$out" ); }
printf 'RUNTIME=podman\n' > "$ENV"

t "the dispatch sandbox really has no container runtime on PATH"
got="$( ( PATH="$TMP/tc:$TMP/sys"; for r in "${_RUNTIME_SUPPORTED[@]}"; do command -v "$r"; done ) )"
if [ -z "$got" ]; then ok; else bad "found $got"; fi

t "inside a container, RUNTIME=podman from .env does not abort the build"
got="$(INCONT=1 dispatch :)"; if [ "${got%%|*}" = 0 ]; then ok; else bad "exit $got"; fi

t "DUPLO_BUILD_NATIVE=1 outranks a missing RUNTIME"
got="$(INCONT=0 dispatch 'export DUPLO_BUILD_NATIVE=1')"; if [ "${got%%|*}" = 0 ]; then ok; else bad "exit $got"; fi

t "on a host, a named-but-missing RUNTIME is still fatal, and says why"
got="$(INCONT=0 dispatch :)"
if [ "${got%%|*}" = 1 ] && [[ "$got" == *"RUNTIME='podman' was requested but 'podman' is not on PATH"* ]]; then ok; else bad "$got"; fi
: > "$ENV"

# DUPLO_AGENT_ROUTES (agent|legacy) is read by scripts/_target.sh from the environment only, and the route probe runs
# inside the builder container, so the run command has to carry it in; otherwise the override is silently ignored.
mkdir -p "$TMP/runbin"
printf '#!/usr/bin/env bash\nif [ "$1" = run ]; then printf "ARG:%%s\\n" "$@"; fi\nexit 0\n' > "$TMP/runbin/docker"; chmod +x "$TMP/runbin/docker"
run_args() { ( export PATH="$TMP/runbin:$PATH" DUPLO_UID=1000 DUPLO_GID=1000; RUNTIME=docker; BUILDER_IMAGE=test.local/builder:x; eval "$1"; builder_run_direct scripts/build-extension.sh extensions/x 2>&1 ); }

t "DUPLO_AGENT_ROUTES=legacy reaches the build container"
: > "$ENV"; got="$(run_args 'export DUPLO_AGENT_ROUTES=legacy')"
if grep -qx 'ARG:DUPLO_AGENT_ROUTES=legacy' <<<"$got"; then ok; else bad "$got"; fi

t "DUPLO_AGENT_ROUTES=agent reaches the build container"
: > "$ENV"; got="$(run_args 'export DUPLO_AGENT_ROUTES=agent')"
if grep -qx 'ARG:DUPLO_AGENT_ROUTES=agent' <<<"$got"; then ok; else bad "$got"; fi

t "an unset DUPLO_AGENT_ROUTES is passed empty, which the probe treats as not set"
: > "$ENV"; got="$(run_args 'unset DUPLO_AGENT_ROUTES')"
if grep -qx 'ARG:DUPLO_AGENT_ROUTES=' <<<"$got"; then ok; else bad "$got"; fi

t "docker-compose.yml forwards it to the builder service too"
if grep -qF 'DUPLO_AGENT_ROUTES=${DUPLO_AGENT_ROUTES:-}' docker-compose.yml; then ok; else bad "missing from docker-compose.yml"; fi

echo
echo "passed $PASS, failed $FAIL"
[ "$FAIL" -eq 0 ]
