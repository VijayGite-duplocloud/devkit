# Using Gemini, GPT and other non-Claude models

The DevKit agent can run on a model that isn't Claude, such as Gemini, GPT or an open-weight model.
To do that, you point it at an **LLM gateway** that serves the model. In `./run.sh` that is option
**3) LLM gateway**.

This page covers, in order:

1. [Why a gateway](#why-a-gateway) is needed.
2. [Which gateway](#which-gateway) to use.
3. [You bring the gateway](#you-bring-the-gateway): getting one running, with [Bifrost setup](#set-up-bifrost)
   as the example, both [on this machine](#bifrost-on-this-machine) and
   [in a DuploCloud tenant](#bifrost-in-a-duplocloud-tenant) in front of Bedrock.
4. [Connecting the agent](#connect-the-agent-gemini-example), using Gemini as the example, and
   [pointing a portal at Bifrost](#point-a-portal-at-bifrost).
5. The known [caveats](#caveats).

For the variables and flags themselves, see [configuration.md](configuration.md#llm-provider) and the
`--gateway-*` flags in [cli-reference.md](cli-reference.md).

## Why a gateway

The `claude-code-agent` speaks one API: the **Anthropic Messages API** (`POST /v1/messages`). Gemini, GPT
and the open-weight models don't, so something has to translate between them. That's the gateway's job.

An LLM gateway is a proxy that sits between your applications and one or more model providers (such as
OpenAI, AWS Bedrock or Gemini). It gives you a single API to route, govern and monitor model traffic,
instead of wiring every app to each provider's SDK, request format and API key. For DevKit, the gateway
accepts Anthropic-style requests, calls the real model with its own provider credentials, and returns the
answer in Anthropic's shape.

DevKit works with **any gateway that exposes an Anthropic-compatible endpoint**, for example OpenRouter,
Bifrost, LiteLLM or Snowflake Cortex. The agent only needs three things from it: the gateway's base URL,
a token if the gateway needs one, and the model name.

## Which gateway

The recommended gateway is **[Bifrost](https://docs.getbifrost.ai/overview)**. It runs locally or in
production, and keeps traffic and provider keys on infrastructure you control.

Any other Anthropic-compatible gateway also works. As a rule of thumb:

- **OpenRouter** is the quickest start. It's SaaS, there's nothing to run, and it serves many vendors'
  models behind one key.
- **LiteLLM**, like Bifrost, is self-hosted. It can also front models on your own cloud account
  (Bedrock, Vertex AI, Azure).

## You bring the gateway

`./run.sh` **does not deploy a gateway**. It connects to one that is already running. Before you pick
option 3, have one of these ready:

| Kind | Examples | Base URL you give `run.sh` |
| --- | --- | --- |
| SaaS | OpenRouter | `https://openrouter.ai/api` |
| Self-hosted, on this machine | Bifrost, LiteLLM | `http://host.docker.internal:<port>` (not `localhost`; see [Caveats](#caveats)), plus `/anthropic` for Bifrost |
| Self-hosted, elsewhere | Bifrost, LiteLLM on a server or cluster | That server's URL, e.g. `https://<bifrost-host>/anthropic` |

Make sure the gateway already lists the model you want, and that a direct request to it works, before
you point the agent at it. If the gateway can't reach the model, the agent can't either.

### Set up Bifrost

There are two ways to run Bifrost:

- [On this machine](#bifrost-on-this-machine), for quick local testing.
- [In a DuploCloud tenant](#bifrost-in-a-duplocloud-tenant), in front of a Bedrock model, for a shared
  or production gateway.

Bifrost serves its Anthropic-compatible API under the `/anthropic` path, so the base URL you give
`run.sh` always ends in `/anthropic`.

#### Bifrost on this machine

1. **Install and start Bifrost.** Use NPX for quick local testing, or Docker for containerized
   deployments.

   Option A, quick start with NPX:

   ```bash
   npx -y @maximhq/bifrost
   ```

   Option B, Docker:

   ```bash
   docker pull maximhq/bifrost
   docker run -p 8080:8080 -v $(pwd)/data:/app/data maximhq/bifrost
   ```

   The `-v $(pwd)/data:/app/data` mount keeps your provider keys, routing rules and logs across container
   restarts, so you don't lose configuration or history when the container is stopped or recreated.

2. **Configure it in the web dashboard** at `http://localhost:8080`. Add your provider keys and the
   models you want to serve. See the [Bifrost documentation](https://docs.getbifrost.ai/overview) for
   guidance.

3. **Note the base URL for `run.sh`.** For Bifrost on this machine on port 8080, that is
   `http://host.docker.internal:8080/anthropic`. A local Bifrost needs no token unless you turn on
   virtual keys.

#### Bifrost in a DuploCloud tenant

This deploys Bifrost into a DuploCloud tenant with a FluxCD HelmRelease, in front of a Bedrock model
(the example uses GLM 5). Bifrost calls Bedrock with the **tenant IAM role**, so there are no static
AWS keys. Clients reach it through one HTTPS URL and one **virtual key**.

##### Values to fill in

Replace these placeholders everywhere in this section.

| Placeholder | What it is | Example |
| --- | --- | --- |
| `<portal-url>` | DuploCloud portal where Bifrost runs | `https://duplo.example.com` |
| `<plan>` | DuploCloud infrastructure (plan) name | `nonprod` |
| `<tenant>` | DuploCloud tenant name | `mytenant` |
| `<namespace>` | Tenant namespace (`duploservices-<tenant>`) | `duploservices-mytenant` |
| `<bifrost-host>` | Public DNS name for Bifrost | `bifrost.example.com` |
| `<cert-arn>` | ACM certificate for the host | `arn:aws:acm:...` |
| `<aws-region>` | Bedrock region | `us-east-1` |
| `<model-id>` | Bedrock model ID | `zai.glm-5` |
| `<vk-name>` | Virtual key name | `helpdesk` |

##### Prerequisites

- Admin access to the DuploCloud portal.
- `duploctl` and `kubectl` installed.
- A JIT kubeconfig for the tenant:

  ```bash
  duploctl jit update_kubeconfig --host <portal-url> --plan <plan> --tenant <tenant> --interactive
  ```

- AWS access to the account (`duploctl jit aws`) for the IAM step.
- The model `<model-id>` enabled in Bedrock in `<aws-region>`.

##### Step 1: Create the encryption key secret

Bifrost uses this key to encrypt the configuration it stores.

```bash
kubectl -n <namespace> create secret generic bifrost-encryption-key \
  --from-literal=encryption-key="$(openssl rand -base64 32)"
```

##### Step 2: Create the dashboard admin secret

Bifrost v2.4 needs dashboard login turned on before you can create virtual keys. Keep the password in
your password manager (for example 1Password). Never commit it, or paste it into a ticket or chat.

```bash
kubectl -n <namespace> create secret generic bifrost-admin \
  --from-literal=username=admin \
  --from-literal=password="<strong-password>"
```

##### Step 3: Deploy Bifrost (HelmRepository + HelmRelease)

Save this as `flux-bifrost.yaml` and run `kubectl apply -f flux-bifrost.yaml`.

```yaml
apiVersion: source.toolkit.fluxcd.io/v1
kind: HelmRepository
metadata:
  name: bifrost
  namespace: <namespace>
spec:
  url: https://maximhq.github.io/bifrost/helm-charts
  interval: 1h
---
apiVersion: helm.toolkit.fluxcd.io/v2
kind: HelmRelease
metadata:
  name: bifrost
  namespace: <namespace>
spec:
  interval: 10m
  chart:
    spec:
      chart: bifrost
      version: 2.1.50
      sourceRef:
        kind: HelmRepository
        name: bifrost
  values:
    image:
      tag: "v2.4.0"
    nodeSelector:
      tenantname: <namespace>
    storage:
      mode: sqlite
      persistence:
        enabled: true
        size: 10Gi
        storageClass: gp3
    bifrost:
      encryptionKeySecret:
        name: bifrost-encryption-key
        key: encryption-key
      governance:
        authConfig:
          isEnabled: true
          existingSecret: bifrost-admin
          usernameKey: username
          passwordKey: password
      providers:
        bedrock:
          keys:
            - name: bedrock-tenant-role
              value: ""                # empty = use the tenant IAM role
              weight: 1
              models: ["<model-id>"]   # pin the model
              bedrock_key_config:
                region: <aws-region>
      plugins:
        governance:
          enabled: true
          config:
            is_vk_mandatory: true      # every call needs a virtual key
    service:
      type: ClusterIP
      port: 8080
```

Check that it is ready:

```bash
kubectl -n <namespace> get helmrelease bifrost
kubectl -n <namespace> get pods -l app.kubernetes.io/name=bifrost
```

##### Step 4: Give the tenant role Bedrock access

The tenant IAM role (`<namespace>`) needs a policy that allows:

- `bedrock:InvokeModel` and `bedrock:InvokeModelWithResponseStream` on `<model-id>`.
- `bedrock:ListFoundationModels` on `*`:

  ```json
  {"Sid": "ListModels", "Effect": "Allow", "Action": ["bedrock:ListFoundationModels"], "Resource": "*"}
  ```

##### Step 5: Create the virtual key

Open the dashboard with a port-forward, and log in with the admin user from Step 2.

```bash
kubectl -n <namespace> port-forward svc/bifrost 8080:8080
# then open http://localhost:8080
```

In the dashboard, go to **Virtual Keys → Create**:

- **Name:** `<vk-name>`
- **Provider:** `bedrock`, model `<model-id>` only.
- **Key:** select `bedrock-tenant-role`. Without it, calls fail with `no keys found`.

Save the key value in your password manager and share it from there.

##### Step 6: Expose it with an ingress

In the DuploCloud portal, create an ingress named `bifrost` (ALB, HTTPS 443, certificate `<cert-arn>`)
with host `<bifrost-host>` and these rules:

| Path | Type | Service | Port | Used for |
| --- | --- | --- | --- | --- |
| `/v1` | Prefix | `bifrost` | 8080 | OpenAI-style API |
| `/anthropic` | Prefix | `bifrost` | 8080 | Anthropic-style API (the DevKit agent and the HelpDesk) |

The dashboard (`/`) and `/api` are deliberately not exposed. Use the port-forward from Step 5 for those.

##### Step 7: Test

Take the key from your password manager and export it as `VK`, then:

```bash
curl https://<bifrost-host>/v1/chat/completions \
  -H "Authorization: Bearer $VK" -H 'Content-Type: application/json' \
  -d '{"model":"bedrock/<model-id>","messages":[{"role":"user","content":"hi"}]}'
```

The agent reaches Bifrost through `/anthropic`, not `/v1`, so test that route too. The call above still
returns `200` when the `/anthropic` ingress rule is missing or mistyped:

```bash
curl https://<bifrost-host>/anthropic/v1/messages \
  -H "Authorization: Bearer $VK" -H 'anthropic-version: 2023-06-01' -H 'Content-Type: application/json' \
  -d '{"model":"bedrock/<model-id>","max_tokens":64,"messages":[{"role":"user","content":"hi"}]}'
```

The key goes in `Authorization: Bearer`, the same header the agent sends from `ANTHROPIC_AUTH_TOKEN`.

| Test | Expected result |
| --- | --- |
| Call with the key | `200`, a reply from the model |
| Call `/anthropic/v1/messages` with the key | `200`, an Anthropic-format reply (the route the agent uses) |
| Call without a key | `401` |
| Key with a model it is not allowed | `403` |

##### What gets created

| Resource | Name | Notes |
| --- | --- | --- |
| HelmRepository | `bifrost` | Bifrost Helm chart repo |
| HelmRelease | `bifrost` | Chart 2.1.50, image v2.4.0 |
| Secret | `bifrost-encryption-key` | Encrypts the stored config |
| Secret | `bifrost-admin` | Dashboard admin login |
| PVC | from the chart | 10Gi gp3, SQLite data |
| Service | `bifrost` | ClusterIP, port 8080 |
| Virtual key | `<vk-name>` | One model only, kept in the password manager |
| Ingress / ALB | `bifrost` | Paths `/v1` and `/anthropic` |
| IAM policy | on the tenant role | Bedrock invoke + list models |

##### Values for `run.sh`

| `run.sh` prompt / flag | Value |
| --- | --- |
| `--gateway-url` | `https://<bifrost-host>/anthropic` |
| `--gateway-token` | the `<vk-name>` virtual key |
| `--gateway-model` | `bedrock/<model-id>` |

Then continue with [Connect the agent](#connect-the-agent-gemini-example), or, for an agent that is
already registered in a portal, [Point a portal at Bifrost](#point-a-portal-at-bifrost).

##### Make Bifrost VPN-only (optional)

With the setup above, the Bifrost load balancer is public and protected only by the virtual key. To make
it private (VPN only) and still let the HelpDesk reach it, use a private load balancer plus VPC peering
to the HelpDesk VPC.

| Placeholder | What it is |
| --- | --- |
| `<bifrost-vpc-cidr>` | CIDR of the VPC where Bifrost runs |
| `<helpdesk-vpc-cidr>` | CIDR of the VPC where the HelpDesk runs |
| `<vpn-cidr>` | CIDR of the VPC where the DuploCloud VPN runs |

Do the peering first and switch the load balancer last, so the HelpDesk never loses access.

1. **Create the peering request (Bifrost account).** Go to **VPC → Peering connections → Create**, from
   `<bifrost-vpc-cidr>` to `<helpdesk-vpc-cidr>` in the HelpDesk account.
2. **Accept the peering (HelpDesk account).** Go to **VPC → Peering connections** and accept the request.
3. **Add routes on both sides.**
   - Bifrost side: in the private subnet route tables, add `<helpdesk-vpc-cidr>` → the peering
     connection.
   - HelpDesk side: in the private subnet route tables where the HelpDesk nodes run, add
     `<bifrost-vpc-cidr>` → the peering connection.
4. **Allow traffic on the load balancer security group.** Allow port 443 from `<vpn-cidr>` (VPN users)
   and from `<helpdesk-vpc-cidr>` (HelpDesk).
5. **Make the load balancer private.** In the DuploCloud ingress `bifrost`, set it to internal
   (`isPublic: false`). DuploCloud creates a new internal load balancer and points `<bifrost-host>` to
   it. Expect about 1–3 minutes of downtime.
6. **Test.**
   - From a laptop on the VPN, open `https://<bifrost-host>`.
   - From a HelpDesk pod, call `https://<bifrost-host>/anthropic` with the key.
   - From the internet without the VPN, the call should fail.

With this setup, the HelpDesk base URL and settings do not change, and the HelpDesk reaches Bifrost over
the peering, so it doesn't need the VPN. Only direct access to Bifrost (the dashboard, or the API from a
laptop) needs the VPN.

## Connect the agent: Gemini example

The shape of the command:

```bash
./run.sh --model gateway \
  --gateway-url <gateway base URL, without /v1/messages> \
  --gateway-token <gateway API key; omit if it needs none> \
  --gateway-model <the Gemini model id as the gateway lists it>
```

To answer the menu instead, run `./run.sh`, choose **3**, and give the same three values when it asks.

Copy the model name from the gateway's own model list. Each gateway names models its own way (OpenRouter
prefixes them with the vendor, such as `google/…`), and the agent sends the name through unchanged.

When the run finishes, open a ticket in the portal and send a short prompt. An answer means the agent, the
gateway and the model are connected.

Already running on another provider? Switch in place, without `--reset` or a DB wipe:

```bash
./scripts/switch-llm.sh gateway --gateway-url <url> --gateway-token <token> --gateway-model <model>
```

### Point a portal at Bifrost

When the HelpDesk runs in a different portal or account from Bifrost, it reaches Bifrost through the
public (or peered) HTTPS URL and the `/anthropic` route. Nothing is deployed on the HelpDesk side; you
only set the LLM gateway in the HelpDesk UI.

1. **Set the LLM gateway.** In the HelpDesk portal:
   1. Go to **AI Admin → Providers → LLMs**.
   2. Click the LLM you want to point to Bifrost.
   3. Click **Credentials** and open the listed credential.
   4. Edit these values, then save:

      | Setting | Value | Becomes env var |
      | --- | --- | --- |
      | Base URL | `https://<bifrost-host>/anthropic` | `ANTHROPIC_BASE_URL` |
      | Auth token | the `<vk-name>` virtual key | `ANTHROPIC_AUTH_TOKEN` |
      | Model | `bedrock/<model-id>` | |

   These are the same variables `run.sh` writes for option 3.

2. **Add Bifrost to the model list, if it isn't listed.**
   1. Go to **AI Admin → LLM Settings → LLM Mappings**.
   2. Click **Default Model**.
   3. Add **Bifrost** and save.

3. **Test from the HelpDesk.** Create a ticket in the AI HelpDesk, select the **Bifrost** model, ask a
   question, and check that a response comes back.

## Caveats

- **Context window.** The Claude CLI doesn't know the context window of a model id it doesn't recognise,
  and without one, long sessions fail with a 400 instead of compacting. So when you pick the gateway,
  `run.sh` declares one: `CLAUDE_CODE_MAX_CONTEXT_TOKENS=262144`, and compaction at
  `CLAUDE_CODE_AUTO_COMPACT_WINDOW=200000`. If your model's real window is smaller, lower both with
  `--gateway-max-context-tokens` and `--gateway-compact-window`. Keep the compact window below the max.
- **Snowflake Cortex** rejects Claude Code's experimental beta headers with `400 invalid beta flag`.
  Pass `--gateway-disable-betas 1`. OpenRouter, Bifrost and LiteLLM strip those headers themselves and
  don't need it.
- **`localhost` vs `host.docker.internal`.** The agent runs in a container, where `localhost` is the
  container itself. For a gateway running on your machine, use `http://host.docker.internal:<port>`.
  `run.sh` warns if you type `localhost`.
- **One model in the picker.** For a gateway, only the model you supplied is registered
  (`CLAUDE_EXTRA_MODELS` stays blank), because each gateway names models its own way.
- **Knowledge Base uploads still need Bedrock.** Document ingestion uses Bedrock's embedding model,
  whatever LLM the agent runs on. See [configuration.md](configuration.md#knowledge-base).
