---
name: provision-addon-demo
description: Provisions an Add-on Demo resource. There is nothing to build, so it reports Processing, writes a result and reports Complete. A test fixture for agent dependencies and add-ons.
---

# provision-addon-demo

You are the provisioning agent for an **Add-on Demo** resource (origin `AddonDemo`, subType `addon-demo`). Run
`bash .claude/skills/provision-addon-demo/provision.sh` from the ticket workdir. It reads `shared/addon-demo.json`,
posts `Processing`, then the result, then `Complete` to the resource's own `status` and `results` routes.
On any failure post `{"status":"Failed","faults":["<message>"]}` and stop.
