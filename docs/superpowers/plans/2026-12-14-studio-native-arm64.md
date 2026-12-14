# Studio exit reporting Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `run.sh` reports the studio container's exit code and last log lines when it dies or never answers, instead of a silent wait.

**Architecture:** Two runtime helpers and one pure policy function in `scripts/_runtime.sh`; `run.sh`'s studio wait loop calls them. The platform unpin itself is already on the branch (rebased from PR #21).

**Tech Stack:** bash, docker / podman compose.

**Spec:** `docs/superpowers/specs/2026-12-14-studio-native-arm64-design.md`

## Global Constraints

- Works with both `docker` and `podman` (`$RUNTIME`); never call `docker` directly (test-runtime.sh enforces this).
- Anything the helpers cannot determine is "not died": never a new way for the kit to refuse to start.
- Log tail: 30 lines.

## Review Focus

- A container kept from an earlier run with restarts already counted must not read as died: baseline test in Task 1.
- `restarting` with a non-zero exit (restart: unless-stopped crash loop) reads as died: Task 1.
- Empty state (runtime query failed) reads as not died: Task 1.
- Timeout with the container still "Up" exits 1 with diagnostics: Task 2 static check.
- Linux x86_64 healthy start unchanged: loop still breaks on `/healthz`, Task 2 static check.

---

### Task 1: runtime helpers

**Files:** Modify `scripts/_runtime.sh` (append), Test `tests/test-runtime.sh`

**Interfaces:**
- Produces: `runtime_service_state <service>` → prints `"<status> <exit-code> <restart-count>"` or nothing;
  `runtime_service_died <baseline-restarts> "<state>"` → 0 died, 1 not;
  `runtime_service_report <service> "<state>"` → prints diagnostics to stderr.

- [ ] Tests in `tests/test-runtime.sh`, section "studio exit detection":
  `runtime_service_died 0 "exited 139 0"` → 0; `0 "dead 1 0"` → 0; `0 "restarting 139 2"` → 0;
  `0 "running 0 2"` → 0 (two restarts since the baseline); `0 "running 0 1"` → 1 (one restart is forgiven);
  `0 "restarting 1 1"` → 1; `3 "running 0 4"` → 1 (restarts from an earlier run);
  `0 "running 0 0"` → 1; `0 ""` → 1; `0 "created 0 0"` → 1.
  `runtime_service_report` with a stubbed `$RUNTIME` printing logs: output names the exit code, mentions
  `STUDIO_PLATFORM` for 139, "out of memory" for 137, and includes the stub's log lines.
- [ ] Run `bash tests/test-runtime.sh`: new cases FAIL.
- [ ] Implement. State: `$RUNTIME compose ps -a -q <svc>` then `$RUNTIME inspect -f '{{.State.Status}} {{.State.ExitCode}} {{.RestartCount}}'`. Report: `$RUNTIME compose logs --tail 30 <svc>`.
- [ ] Run `bash tests/test-runtime.sh`: all pass. Commit `DUPLOAI-6145: …`.

### Task 2: run.sh studio wait

**Files:** Modify `run.sh` (studio wait loop), Test `tests/test-runtime.sh` (static checks)

- [ ] Static tests: run.sh takes a baseline with `runtime_service_state duplo-ai-studio` after `compose up -d`;
  the wait loop calls `runtime_service_died`; the loop is followed by a timeout branch that calls
  `runtime_service_report` and `exit 1`.
- [ ] Run: FAIL.
- [ ] Implement: on died → ` failed.` + report + exit 1; on timeout → ` timed out.` + report + exit 1.
- [ ] Run the whole suite; `bash -n run.sh`. Commit.
