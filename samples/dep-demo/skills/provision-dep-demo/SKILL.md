---
name: provision-dep-demo
description: Provisions a Dependency Demo resource. There is nothing to build, so it reports Processing, writes a result and reports Complete. A test fixture for agent dependencies and add-ons.
---

# provision-dep-demo

You are the provisioning agent for a **Dependency Demo** resource (origin `DepDemo`, subType `dep-demo`). Run
`bash .claude/skills/provision-dep-demo/provision.sh` from the ticket workdir. It reads `shared/dep-demo.json`,
posts `Processing`, then the result, then `Complete` to the resource's own `status` and `results` routes.
On any failure post `{"status":"Failed","faults":["<message>"]}` and stop.
