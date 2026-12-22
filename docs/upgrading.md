# Upgrading

Taking newer dev-kit framework versions without losing your agents or your configuration.

## The short version

```bash
./scripts/upgrade_dev_kit.sh --version <branch|tag|commit>   # default: main
./run.sh
```

`extensions/` and `.env` are never touched. The next `./run.sh` adopts any changed framework defaults —
new image tags — into your `.env` automatically, while keeping anything you pinned.

## What the upgrade replaces

`upgrade_dev_kit.sh` clones the dev kit from a **fixed official URL** — hardcoded in `scripts/_devkit.sh`,
never taken from your `git remote` or user input, so an adopted repo cannot redirect a framework upgrade at
an untrusted source. It then refreshes only an allowlist of framework-owned paths.

| Kind | Paths | Behavior |
| --- | --- | --- |
| Wholly framework-owned | `.claude/` `.github/` `nginx/` `packages/` `samples/` `scripts/` | Mirrored, including deletion of stale files **inside** those directories. |
| Shared with you | `docs/` | Framework files are overwritten and added; **nothing is deleted**, so docs you write here survive. |
| Individual files | `.env.example` `.gitignore` `docker-compose.yml` `logs.sh` `README.md` `run.sh` `stop.sh` | Overwritten in place, never deleted. |

Everything else — `extensions/`, `.env`, compose overrides, and any file you add — is preserved.

**If you're upgrading past the Extension→Agent rename:** `scripts/build-extension.sh` now writes
`dist/agent.zip` instead of `dist/extension.zip`, so rebuild after upgrading, and update any custom CI step
of your own that specifically reads `dist/extension.zip`. Your existing dev workspace keeps its
`extension-dev` name — it is reused, not recreated or renamed.

Flags:

| Flag | Effect |
| --- | --- |
| `--version <ref>` | Branch, tag, or commit to move to. Default `main`. |
| `--yes`, `-y` | Skip the interactive confirmation, for scripted or CI use. |

## How defaults are adopted

Framework-shipped defaults — the image tags — live in
`.env.example`. An upgrade changes that file, but it never touches your `.env`. `run.sh` bridges the two on
every run.

The tracked keys are `STUDIO_TAG`, `AGENT_TAG`, `UI_TAG`, `XTERM_TAG`, and `INSTALLER_TAG`. (`STUDIO_PLATFORM` is
still tracked in code, but `.env.example` no longer ships a value for it, and a key the example leaves blank is
skipped, so it is adopted only if a future release pins it again.) Nothing
licensing-related is adopted or overwritten this way — `Licensing__Token` is yours, not a framework
default, and the license server URL is a built-in rather than a shipped `.env` value.

For each one, `run.sh` compares three values:

| Value | Source |
| --- | --- |
| the new default | `.env.example` |
| the last-applied default | `.env.defaults` — gitignored bookkeeping, rewritten every run |
| your current value | `.env` |

If your current value is empty or still equals the last-applied default, you have not diverged, so the new
default is adopted. If it differs, you pinned it — and it is kept. Adoptions are announced:

```
==> Adopted updated defaults from .env.example: STUDIO_TAG=branch-main-abc1234
```

### Pinning a tag

Pass `--studio-tag`, `--ui-tag`, or `--agent-tag`, or hand-edit `.env`. Either way the key stops tracking
`.env.example` and stays where you put it across upgrades.

### Un-pinning a tag

Delete its line from `.env` — or from `.env.defaults` — and re-run `./run.sh`. It resumes tracking the
framework default.

## Opting in to access control on existing agents

Newer platforms authorize resources through hierarchical permission sets. Joining that model is
**opt-in per resource**: a controller with no declaration keeps its current behavior (any workspace
member can CRUD the resource, and it never appears in the permission-set editor). The samples and
the scaffold now declare their nodes, so newly-created agents opt in by default —
`[AccessControl(Parent = typeof(Workspace), ParentIdProperty = "OwnerWorkspaceId")]` on top-level
resources, `[AccessControl(Parent = typeof(<ParentEntity>), ParentIdProperty = "Spec.ParentId")]`
on children (see `.claude/skills/duplo-extension-dev/reference/18-access-control.md`).

An upgrade never edits your code under `extensions/`, so an existing agent does **not** gain the
declaration automatically, and nothing forces it. To opt in: add the attribute (plus
`using Duplo.Ai.DataManagement.AccessControl;` / `using Duplo.Ai.Model;`), bump `manifest.version`,
rebuild, and reload.

Two things to know before reloading in a shared environment:

- The attribute compiles only against a host whose SDK ships the access-control types; on an older
  host the build fails with `CS0246: AccessControl not found` — upgrade the host first. Check what
  yours serves with `GET /v1/aiservicedesk/agent-studio/sdk-bundle` (`…/extensions/sdk-bundle` on a platform that predates the agent names).
- Opting in is a behavior change for non-admin users: permission sets with a broad workspace grant
  (ALL verbs, "applies to whole subtree" — including every set migrated from the legacy model) keep
  working with no admin action, but users with narrow grants need the new node (and any named
  actions) granted before they can reach the resource again.

## Upgrading the vendored UI library

The `@duplocloud-internal/ng-common-lib` tarball that samples build against is vendored, not fetched from a
registry. Refreshing it is a separate procedure with its own constraints — see
[UPGRADING-ng-common-lib.md](UPGRADING-ng-common-lib.md).

The tarball is proprietary and is **not** covered by the Apache license on the rest of the kit. See
[TERMS.md](../TERMS.md).

## .NET 10 and the target framework

Agent SDK 1.2.0 moved the host to .NET 10 and ships only `net10.0` reference assemblies. A `net10.0` build
does not load on a .NET 8 host, and a `net8.0` build loads on both, so the build picks the framework from the
host SDK version it reads: `net10.0` from 1.2.0, `net8.0` below it. Nothing in an existing agent has to
change for that. The framework goes into the build as a property, so the `net8.0` in your csproj is only what an
IDE opens the project with. If you want the IDE and a plain `dotnet publish` to agree with the script, give the
csproj the rule the samples carry, two `TargetFramework` lines conditioned on `DuploSdkVersion`, and put them
after the `DuploSdkVersion` default. A test project that references the backend needs the same rule.

Build against each host you ship to. The installer hands a host only a build whose SDK version matches, so an
environment still on 1.0.x and one on 1.2.0 each take the bundle built against their own SDK. The toolchain
image ships the .NET 10 SDK, which builds both, and the .NET 8 runtime beside it, which the obfuscation step needs
to run on a `net8.0` bundle; a `--native` build needs .NET SDK 10 installed for a 1.2.0 host, and the .NET 8
runtime as well to release a `net8.0` bundle from a DuploCloud repository.

## After an upgrade

1. `./run.sh` — picks up new image tags and re-runs the idempotent setup steps.
2. Rebuild and redeploy your agents. The build compiles against the SDK published by the running
   platform, so a studio image change can mean a new SDK:

   ```bash
   ./scripts/build-all.sh && ./scripts/deploy-all.sh
   ```

3. If a build fails right after an upgrade, start with
   [the host-SDK entry in troubleshooting](troubleshooting.md#the-agent-build-cannot-reach-the-host-sdk).
4. If the upgrade replaced a `release.yml` that used `.github/extension-publishers.json`, the release flow has
   changed underneath you. Follow
   [Moving an existing repository onto this flow](releasing-extensions.md#moving-an-existing-repository-onto-this-flow)
   before the next push to `main`.
