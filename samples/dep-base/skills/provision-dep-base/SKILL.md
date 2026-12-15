---
name: provision-dep-base
description: Provisions a Dependency Base resource. There is nothing to build, so it reports Processing, writes a result and reports Complete. A test fixture for agent dependencies and add-ons.
---

# provision-dep-base

You are the provisioning agent for a **Dependency Base** resource (origin `DepBase`, subType `dep-base`). Run
`bash .claude/skills/provision-dep-base/provision.sh` from the ticket workdir. It reads `shared/dep-base.json`,
posts `Processing`, then the result, then `Complete` to the resource's own `status` and `results` routes.
On any failure post `{"status":"Failed","faults":["<message>"]}` and stop.
