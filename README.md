# DuploCloud Agent Developer Kit

[![License: Apache 2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/duplocloud/devkit?label=release)](https://github.com/duplocloud/devkit/releases)

Run the DuploCloud Agentic Platform on your laptop in containers, then build your own Agent against it. Each Agent you write ships a backend, a UI, and its own provisioning, and hot-loads into the running platform with no restart.

> **Naming note:** Agents were previously called Extensions. Paths (`extensions/<name>/`), REST routes,
> Mongo collections, env vars, and script names still say `extension` on purpose — that is a deliberate
> backward-compatibility boundary, not an incomplete rename.

![The DuploCloud platform running locally, with the New Extension form filled in](docs/images/devkit-new-extension.png)

## Why you'd want it

- **A whole platform, locally.** Seven containers, one command.
- **Your own resource types.** Not plugins bolted on the side — they get a REST API, a portal UI, and a
  provisioning workflow, exactly like the built-in types.
- **Hot-load, no restart.** Build, deploy, and the new type is live in the UI seconds later.
- **AI-guided authoring.** `/duplo-agent` in Claude Code scaffolds and builds an Agent from a
  plain-language requirement.

## Quick start

You need **a container runtime with Compose v2** (docker or podman — set `RUNTIME`
in `.env` to pin one, otherwise it is auto-detected), **Python 3**, and access to an LLM. `./run.sh` prompts for
Anthropic, AWS Bedrock, an Anthropic-compatible LLM gateway (OpenRouter, Bifrost, LiteLLM, …), or your own
Claude Code subscription. For Gemini, GPT or another non-Claude model, use a gateway — see
[LLM gateways](docs/llm-gateways.md).

```bash
git clone https://github.com/duplocloud/devkit my-agent && cd my-agent
./run.sh
```

First run asks for an admin **email** — a work or personal address you can read right now (privacy-relay
and disposable domains are not accepted) — and DuploCloud emails you a **verification link**. Click it and the run continues on its own, then
asks for a **password** and an **LLM provider** and brings the stack up, registering your chosen provider's
model as the **System default LLM**. Sign in at
**<http://localhost:4210>**.

That is the platform up. To make it *do* something, pick one:

→ **[Quickstart](docs/quickstart.md)** — connect an AWS account with a read-only access key and ask the
agent real questions about it — "list all S3 buckets" — then build your first Agent: a domain whois lookup
that hot-loads into the platform you just started.

→ **[Getting started](docs/getting-started/README.md)** — the full path, one page at a time: adopting the
repo, connecting AWS and Kubernetes, then building **s3-guard** — an Agent that scans every bucket in a
region against six security rules, charts the violations over time, and fixes the ones you tick.

## What you get

| | |
| --- | --- |
| `docker-compose.yml` | The platform from published images: mongo, qdrant, studio, agent, dind, ui, xterm, installer |
| `.env` / `.env.example` | Image tags, auth, LLM credentials, and the build target |
| `run.sh` `stop.sh` `logs.sh` | Lifecycle |
| `scripts/` | Build, deploy, register, and upgrade |
| `samples/` | Worked reference Agents |
| `.claude/` | The `/duplo-agent` authoring command, its skill, and 20 reference guides |
| `extensions/terraform/` | The real, shipping **Terraform agent** — source, fetched once by `run.sh`, disconnected from git and yours to modify |
| `extensions/<name>/` | **Yours** (subject to our and any third party's rights in the underlying software and technology upon which they are built). The one thing an upgrade never touches |

## Installing an agent

The `installer` service installs agents into the running studio and keeps them current.

**Your own build.** Build it into `extensions/[name]/dist/`:

```bash
./scripts/build-extension.sh extensions/[name]
```

The installer installs each build in `extensions/[name]/dist/` that changes while it runs, within about 20 seconds,
including a rebuild at the same version. The studio may keep running the previous backend DLL after a same-version
reload, as `deploy-extension.sh` warns, so bump the version for backend changes.

A build already in `dist/` when the installer starts, as after `./run.sh --reset`, waits for its next rebuild, and so
does an agent you remove. The installer also leaves alone a build older than the installed version, unless that
version failed to load.

`./scripts/deploy-extension.sh extensions/[name]/dist/agent.zip` hands that build to the installer while it runs,
waits for the installer to report it, and exits non-zero with the installer's reason when it does not install it. For
a build the installer leaves alone, with the installer stopped or `EXTENSIONS_ENABLED=false`, for an id in
`EXTENSIONS_EXCLUDE`, or for a zip outside `extensions/`, it loads the zip itself.

The installer reinstalls a same-version rebuild only over a build it installed itself. After a load it did not make,
such as `deploy-extension.sh` with the installer stopped or Agent Studio's in-platform flow, bump the version or
run `./scripts/remove-extension.sh [id]` before relying on the installer for a rebuild.

**From the catalog.** The Available tab lists the agents your license entitles you to, a trial included, and
Install there hands the click to this installer. Unset, the installer uses this prod catalog. A value in `.env`
replaces that default.

```bash
LICENSE_SERVER_URL=https://console.duplocloud.com
URL_ROUTE_URL=https://results.prod-apps.duplocloud.net/urls
CHANNELS_BASE_URL=https://channels.prod-apps.duplocloud.net
CHANNELS_BUCKET=duplo-helpdesk-channels
```

Set `LICENSE_SERVER_URL` empty to leave the catalog off and run on your own builds alone. Re-run `./run.sh` after
changing them. `EXTENSIONS_ENABLED=false` in `.env` stops the installer installing anything,
and `EXTENSIONS_EXCLUDE` takes a JSON array of agent ids it leaves alone. `docker-compose.yml` lists the other
`EXTENSIONS_` keys it passes through.

**How it checks an install.** The installer judges an install by the studio's `/healthz` and the agent's row. It
sees a studio restart only as missed `/healthz` reads spanning at least 5 seconds followed by an answer. A quicker
restart goes unseen, and the row alone then judges the install.

**A load that hangs the studio.** Under compose the installer backs out only through the studio's API, so it cannot
back out a build that hangs the studio when it starts. Stop the studio, disable the agent's row by hand, with
`[id]` its manifest id, and start the studio again:

```bash
docker compose stop duplo-ai-studio
docker compose exec mongo mongosh -u authuser -p "$(grep '^MONGO_ROOT_PASSWORD=' .env | cut -d= -f2-)" \
  --authenticationDatabase admin duplo-ai-helpdesk \
  --eval 'db.loaded_extensions.updateOne({ExtensionId: "[id]", IsCurrent: true}, {$set: {Status: NumberInt(1)}})'
docker compose start duplo-ai-studio
```

To install a fixed build, run `./scripts/remove-extension.sh [id]` and then rebuild. The rebuild has to differ in
content from the build that hung, since the installer may hold that exact build. An install whose load timed out also
waits until you restart the studio, with `docker compose restart duplo-ai-studio`. Under podman, use `podman compose`
for each `docker compose` above.

## Building for more than one SDK version

A host loads only a bundle built against its own SDK version: the loader rejects a bundle whose `manifest.json`
`sdkVersion` differs from the SDK the host runs, so an agent that has to run on hosts at different versions
ships one bundle per version
([why exactness matters](.claude/skills/duplo-extension-dev/reference/06-registration.md#sdk-version-pinning--why-exactness-matters)).
By default `build-extension.sh` takes the SDK from the running host and builds the one bundle that host loads,
at `dist/agent.zip`. To build for several versions, name them and the build takes each SDK from the package
feed instead, with no host at all:

```bash
DUPLO_SDK_VERSIONS=1.0.6,1.0.7 ./scripts/build-extension.sh samples/helloworld
ls samples/helloworld/dist/sdk-*/agent.zip
```

`DUPLO_SDK_VERSIONS` lists the versions, comma-separated or one per line. Each one is restored as the
`Duplocloud.AiHelpdesk.Sdk` package at exactly that version from the `nuget.org` source in `backend/nuget.config`,
so it has to be a version the feed publishes. The frontend is built once and the backend once per version, and
each bundle lands at `dist/sdk-[version]/agent.zip` with that version stamped as its `sdkVersion`. Nothing is
written to `dist/agent.zip`, and a bundle for a version no longer listed is removed by the next build. Leave
`DUPLO_SDK_VERSIONS` unset for the single host build. The build runs in the builder container as usual; pass
`--native` to use a .NET 8 SDK and Node 22 you installed yourself.

A feed build needs no `.env` and no `DUPLO_HOST` or `DUPLO_TOKEN`, since it never calls a host. Those are needed
only to deploy. `./scripts/deploy-all.sh` reads the host's SDK version and hands it the one bundle stamped with
that version, and fails when no built bundle matches, so the version a host reports at
`GET /v1/aiservicedesk/agent-studio/sdk-version` (`…/extensions/sdk-version` on a platform that predates the agent names) has to be in the list. In CI the same list is the repository
variable `DUPLO_SDK_VERSIONS`; see [CLI reference](docs/cli-reference.md#ci-workflows).

## Documentation

| Page | What it covers |
| --- | --- |
| [Getting started](docs/getting-started/README.md) | Prerequisites, adopting the repo, and your first agent |
| [Architecture](docs/architecture.md) | How the services fit together and how hot-loading works |
| [Configuration](docs/configuration.md) | Every `.env` variable, its default, and its effect |
| [CLI reference](docs/cli-reference.md) | `run.sh`, `stop.sh`, `logs.sh`, and every script — flags and behavior |
| [LLM gateways](docs/llm-gateways.md) | Running the agent on Gemini, GPT or another non-Claude model through an LLM gateway |
| [Releasing agents](docs/releasing-extensions.md) | What a push to `main` releases, signs and registers through the release-extension action, who publishes, and how to release to your own portal |
| [Upgrading](docs/upgrading.md) | Taking framework updates without losing your work |
| [Troubleshooting](docs/troubleshooting.md) | Symptoms, causes, and fixes |
| [FAQ](docs/faq.md) | Licensing, data, and platform support |

The full [documentation index](docs/README.md) has everything, including the agent-authoring reference
guides.

## License and use

- **The dev-kit source is open source.** Everything DuploCloud authored here — `run.sh`,
  `scripts/`, `samples/`, `docker-compose.yml`, `nginx/`, `.claude/` — is
  [Apache-2.0](LICENSE). Clone it, modify it, redistribute it. That's the point.
- **The container images are not.** The `quay.io/duplocloud/*` images this kit runs are
  proprietary, licensed separately under [TERMS.md](TERMS.md), and **may not be modified**.
- **The vendored UI library is not, either.** The tarball every sample installs from the repo-root
  `packages/` is the compiled DuploCloud platform UI library
  (`@duplocloud-internal/ng-common-lib`) — proprietary DuploCloud IP, **not open source**,
  and **not covered by the Apache License** despite living under `samples/`. You may build
  your Agents against it and ship the parts your build bundles into a compiled
  Agents; you may not republish, repackage, or modify it. See [TERMS.md](TERMS.md)
  and the `NOTICE` beside each tarball.
- **Production use is allowed.** The Starter Tier can run in production, within the limits your license sets
  (for example, the number of users and Agents). For Pro or Enterprise licensing, contact
  **sales@duplocloud.net**.
- **Your Agents are yours.** DuploCloud claims no rights in anything you write under
  `extensions/`. See [NOTICE](NOTICE) for the full breakdown.

## Policies

| Document | What it covers |
| --- | --- |
| [LICENSE](LICENSE) | **Apache-2.0** — the dev-kit source DuploCloud authored (`run.sh`, `scripts/`, `samples/`, `docker-compose.yml`, `nginx/`, `.claude/`). Use, modify, and redistribute freely. Does **not** cover the vendored library tarballs under `packages/` or `**/frontend/vendor/`. |
| [NOTICE](NOTICE) | The boundary: what Apache-2.0 covers, what it doesn't (the container images and the vendored UI library), and the third-party images. Apache-2.0 §4(d) requires you to keep it in any redistribution. |
| [TERMS.md](TERMS.md) | The proprietary pieces that are *not* Apache-licensed: the **`quay.io/duplocloud/*` container images** (**no modification**, no redistribution) and the **vendored `@duplocloud-internal/ng-common-lib` tarball** (build against it and ship what your build bundles — nothing else). Links the DuploCloud Terms of Service, which also confirm you own your agents. |
| [SECURITY.md](SECURITY.md) | Reporting a vulnerability. **Email `ai-reporting@duplocloud.net` — don't open a public issue.** |
| [PRIVACY.md](PRIVACY.md) | The usage metrics the UI sends if you opt in, tied to your sign-in email — what is collected and what is not. |
| [CONTRIBUTING.md](CONTRIBUTING.md) | PRs improving the *framework* are welcome. Your own agents stay in your repo and don't belong upstream. |
| [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) | Contributor Covenant 2.1 — the behaviour expected in issues and pull requests here, and what happens when it isn't met. Report a problem to `ai-reporting@duplocloud.net`. |
| [SUPPORT.md](SUPPORT.md) | Where to get help and what to expect: **GitHub Issues, best effort, no SLA.** Also what belongs somewhere else. |

See [License and use](#license-and-use) above for the short version, or
**sales@duplocloud.net** for Pro or Enterprise licensing.
