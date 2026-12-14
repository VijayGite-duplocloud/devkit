# Studio runs natively on Apple Silicon, and run.sh reports a studio that dies (DUPLOAI-6145)

## Intent

On Apple Silicon the studio (backend) container ran amd64 under QEMU and crashed with no clear error. `run.sh`
then waited 4.5 minutes on a dot loop and carried on into a login that failed with a message about credentials.
The fix has two parts: run the studio natively, and make `run.sh` say plainly when the studio container dies or
never answers.

## What we know

- Every studio tag the kit pins on `dev`, `main` and `release/1.0.0` publishes `linux/amd64` and `linux/arm64`
  (checked against quay on 2026-12-14). So the ticket's change 1 applies (drop the amd64 default), not change 2
  (warn about emulation).
- PR #21 (duplo-darren, 2026-10-01) already made change 1 properly. It conflicted with `dev` and bundled an
  unrelated builder fix.

## Approaches

1. **Only change the compose default.** Leaves every existing user pinned to amd64, because their `.env` has
   `STUDIO_PLATFORM=linux/amd64` and `run.sh` never adopts a blank example value. Rejected.
2. **Rebase PR #21's first three commits** (compose default, `.env.example`, `.env` migration, unset means native
   in `_runtime.sh`, Rosetta diagnosis removed, docs). Picked: it covers existing users and is already tested.
3. **Write it fresh.** Repeats #21's work for no gain. Rejected.

The builder commit from #21 (`skip runtime resolution for a forced-native build`) is left out. It belongs with
PR #45.

## Exit reporting (new)

- `_runtime.sh` gains `runtime_service_state <service>` (impure: asks the runtime for the service container's
  `status exit-code restart-count`) and `runtime_service_died <baseline-restarts> <state>` (pure: the policy).
- The container died when its status is `exited` or `dead`, or its restart count is two or more past the
  baseline taken right after `compose up`. One restart is forgiven, because `restart: unless-stopped` may heal
  it (a studio that started before mongo was ready), so `restarting` after a single crash still reads as alive.
  The baseline matters because a crash shows up as a restart, not as `exited`, and a container kept from an
  earlier run may already carry restarts.
- `runtime_service_report <service> <state>` prints the exit code, a short meaning for 134 and 139 (abort and
  segfault; on Apple Silicon usually an amd64 image under emulation, with the ways out) and 137 (killed, usually
  out of memory), and the last 30 lines of the service's log.
- `run.sh`'s studio wait checks the state each pass. When the container died, it reports and exits 1. When the
  wait times out (a crash can leave the container "Up", see `runtime_rosetta_check`), it reports the state and
  log tail and exits 1, instead of falling through to a login that blames the password.

## Non-goals

- No change for Linux x86_64 hosts beyond the clearer failure output.
- No change to the image publishing, or to `scripts/check-image-arches.sh`.

## Calls made without asking

- Removing the Rosetta diagnosis code: the user asked for it in.
- The timeout now exits 1 with diagnostics. Before, it fell through and failed one step later with a misleading
  message, so no run that used to succeed now fails.
- 30 log lines, matching what fits on a screen.
