---
name: provision-dep-paid
description: Provisions a Dependency Paid resource. There is nothing to build, so it reports Processing, writes a result and reports Complete. A test fixture for agent dependencies and add-ons.
---

# provision-dep-paid

You are the provisioning agent for a **Dependency Paid** resource (origin `DepPaid`, subType `dep-paid`). Run
`bash .claude/skills/provision-dep-paid/provision.sh` from the ticket workdir. It reads `shared/dep-paid.json`,
posts `Processing`, then the result, then `Complete` to the resource's own `status` and `results` routes.
On any failure post `{"status":"Failed","faults":["<message>"]}` and stop.
