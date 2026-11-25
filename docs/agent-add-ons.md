# Agent add-ons and dependencies

A paid agent can sell **add-ons**: features inside the agent that an administrator unlocks separately. An agent can
also depend on other agents, which the platform installs with it. Both are declared in the DuploCloud console (the
license server), **not** in `manifest.json`. Do not add a `requires` key for either: the installer rejects unknown
`requires` keys.

- [Dependencies](#dependencies)
- [Add-ons](#add-ons)
- [Checking an add-on from the backend](#checking-an-add-on-from-the-backend)
- [Showing add-ons in the UI](#showing-add-ons-in-the-ui)
- [Purchase links](#purchase-links)
- [The sample agents](#the-sample-agents)

## Dependencies

A dependency is either **hard** (the agent does not work without it) or **soft** (it works, with less). A dependency
can itself be free or paid. When someone installs an agent, the console lists what else it needs: hard
dependencies are installed with it, and an agent that others depend on cannot be removed until they are. A paid
dependency is bought from its own checkout link. Nothing about dependencies is visible to the agent's code.

## Add-ons

An add-on belongs to one agent and is sold on top of it. The console decides whether the license in force grants it,
and the studio keeps the answer from its latest check-in:

- A good answer survives a failed check-in for the license grace window (`LicensingOptions.GraceWindow`, 72 hours
  by default). Past that, and before any successful check-in, every add-on is **locked**.
- An offline license never unlocks an add-on.

An agent always sees only its own add-ons. The studio binds them to the agent's manifest id, so the id is never
supplied by the caller.

## Checking an add-on from the backend

Inject `IAgentAddOns` from `Duplo.Ai.Studio.Extensibility`. It needs an SDK version that ships it, which the studio
serves on its SDK feed like the rest of the SDK.

```csharp
public interface IAgentAddOns
{
    bool IsUnlocked(Guid addOnId);
    IReadOnlyList<AgentAddOnState> List();
}

public sealed record AgentAddOnState(Guid Id, string Name, string? Description, bool Unlocked, string? PurchaseUrl);
```

`IsUnlocked` is false for an unknown id. The ids come from the console. Rather than hard-code them, read them from
`List()` by name:

```csharp
var advanced = _addOns.List().FirstOrDefault(a => a.Name == "Advanced Reports");
if (advanced is { Unlocked: true }) { /* run the paid behaviour */ }
```

Gate behaviour on the backend. A locked button in the UI is a hint, not enforcement.

## Showing add-ons in the UI

Hosts that support add-ons provide the string token `REMOTE_AgentAddOns`, like the other `REMOTE_*` tokens. It has
four methods, all returning RxJS Observables:

| Method | Returns |
| --- | --- |
| `list()` | `AgentAddOnState[]` (`id`, `name`, `description`, `unlocked`, `purchaseUrl`, and more) |
| `isUnlocked(id)` | `boolean` |
| `purchaseUrl(id)` | `string \| null`, null when purchase is not available |
| `refresh()` | `AgentAddOnState[]`, after a manual check-in with the console |

Inject it as optional, so the agent still loads on a host without it:

```ts
const token = inject<any>('REMOTE_AgentAddOns' as any, { optional: true });
```

When the token is absent, the same data is available over HTTP through the host `HttpClient`
(`REMOTE_DuploHttpClient`):

- `GET /v1/aiservicedesk/extensions/{extensionId}/add-ons` returns
  `[{id, name, description, unlocked, priceLabel, purchaseStatus, trialEndsAt, cancelAt, purchaseUrl}]`.
- `POST /v1/aiservicedesk/extensions/{extensionId}/add-ons/refresh` runs a manual check-in (throttled to one every
  five seconds) and returns the same list.

If neither answers, show "Add-ons unavailable" rather than an error.
`samples/addon-demo/frontend/src/app/addon.service.ts` shows the token with the HTTP fallback in one place.

## Purchase links

`purchaseUrl` is where an administrator buys the add-on in the console. It is empty when checkout is disabled, and
the SDK and the token both report that as null. Open it in a new tab (`window.open(url, '_blank', 'noopener')`),
then call `refresh()` once the purchase is done so the lock state updates without waiting for the next check-in.
The sample does that when its tab gets focus back after a Buy (`addon-demo.component.ts`, `refreshWhenBack`).
Show the Buy button only on locked add-ons.

## The sample agents

`samples/` holds six small agents that exercise this against a local stack (see
[Pointing at a local console](configuration.md#pointing-at-a-local-console)). Build each with
`./scripts/build-extension.sh samples/<name>`.

| Agent (`duplo.samples.…`) | What it is |
| --- | --- |
| `addon-demo` | Has add-ons. `GET …/environment/extensions/addon-demo/features` returns `[{addOnId, name, unlocked}]` for every add-on `IAgentAddOns.List()` reports, and its page lists each as Locked or Unlocked with a Buy button. |
| `dep-demo` | Depends on `dep-free` (hard, free) and `dep-paid` (soft, paid). |
| `dep-free` | Free, hard dependency of `dep-demo`. Depends on `dep-base` (hard, free). |
| `dep-base` | Free, hard dependency of `dep-free`. |
| `dep-paid` | Paid. Soft dependency of `dep-demo`, hard dependency of `dep-hard-demo`. |
| `dep-hard-demo` | Depends on `dep-paid` (hard). |

The dependency graph and the add-ons are set up in the console against these manifest ids; the agents themselves only
load and show a page naming themselves, apart from `addon-demo`.
