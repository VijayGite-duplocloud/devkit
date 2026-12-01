---
name: provision-dep-hard-demo
description: Provisions a Dependency Hard Demo resource. There is nothing to build, so it reports Processing, writes a result and reports Complete. A test fixture for agent dependencies and add-ons.
---

# provision-dep-hard-demo

You are the provisioning agent for a **Dependency Hard Demo** resource (origin `DepHardDemo`, subType `dep-hard-demo`). Run
`bash .claude/skills/provision-dep-hard-demo/provision.sh` from the ticket workdir. It reads `shared/dep-hard-demo.json`,
posts `Processing`, then the result, then `Complete` to the resource's own `status` and `results` routes.
On any failure post `{"status":"Failed","faults":["<message>"]}` and stop.
