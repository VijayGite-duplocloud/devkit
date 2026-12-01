---
name: provision-dep-free
description: Provisions a Dependency Free resource. There is nothing to build, so it reports Processing, writes a result and reports Complete. A test fixture for agent dependencies and add-ons.
---

# provision-dep-free

You are the provisioning agent for a **Dependency Free** resource (origin `DepFree`, subType `dep-free`). Run
`bash .claude/skills/provision-dep-free/provision.sh` from the ticket workdir. It reads `shared/dep-free.json`,
posts `Processing`, then the result, then `Complete` to the resource's own `status` and `results` routes.
On any failure post `{"status":"Failed","faults":["<message>"]}` and stop.
