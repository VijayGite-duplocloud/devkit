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
can itself be free or paid. When someone installs an agent, the install window lists what else it needs, deepest
first: hard dependencies are installed with it, and soft ones are offered as options. Install stays disabled until
every paid hard dependency is owned. An agent that other agents hard-depend on cannot be removed until they are;
removing one that others only soft-depend on asks for confirmation and then goes ahead. A paid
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
serves on its SDK feed like the rest of the SDK. Against an older studio, a backend that uses it fails to compile
with an unknown `IAgentAddOns` type; set `STUDIO_TAG` to a studio release that includes agent add-ons.

```csharp
public interface IAgentAddOns
{
    bool IsUnlocked(Guid addOnId);
    IReadOnlyList<AgentAddOnState> List();
}

public sealed record AgentAddOnState(
    Guid Id,
    string Name,
    string? Description,
    bool Unlocked,
    string? PurchaseUrl,
    string? PurchaseStatus = null,
    DateTime? TrialEndsAt = null,
    DateTime? CancelAt = null);
```

`PurchaseStatus` is the console's purchase state, such as `trialing` or `active`, and null without a purchase.
`TrialEndsAt` is when a trial ends and `CancelAt` is when a cancelled subscription ends, both in UTC and null when not
set. An add-on on a trial or set to end is still `Unlocked` until that date. These three fields came after the first
five, so they need an SDK built after they were added, and default to null so code that builds the record from the
first five keeps compiling.

`IsUnlocked` is false for an unknown id. The ids come from the console. Rather than hard-code them, read them from
`List()` by name:

```csharp
var advanced = _addOns.List().FirstOrDefault(a => string.Equals(a.Name, "Advanced reports", StringComparison.OrdinalIgnoreCase));
if (advanced is { Unlocked: true }) { /* run the paid behaviour */ }
```

Gate behaviour on the backend. A locked button in the UI is a hint, not enforcement.

## Showing add-ons in the UI

Hosts that support add-ons provide the string token `REMOTE_AgentAddOns`, like the other `REMOTE_*` tokens. It has
five methods. The first four return RxJS Observables; `openPurchase` acts at once and returns nothing:

| Method | Returns |
| --- | --- |
| `list()` | `AgentAddOnState[]` (`id`, `name`, `description`, `unlocked`, `purchaseUrl`, `purchaseStatus`, `trialEndsAt`, `cancelAt`, and more) |
| `isUnlocked(id)` | `boolean` |
| `purchaseUrl(id)` | `string \| null`, null when purchase is not available |
| `refresh()` | `AgentAddOnState[]`, after re-reading the add-ons from the console (at most once every 30 seconds) |
| `openPurchase(id)` | Nothing. Opens the add-on's purchase link in a new tab and refreshes once when the user comes back to the window |

Inject it as optional, so the agent still loads on a host without it:

```ts
const token = inject<any>('REMOTE_AgentAddOns' as any, { optional: true });
```

When the token is absent, the same data is available over HTTP through the host `HttpClient`
(`REMOTE_DuploHttpClient`):

- `GET /v1/aiservicedesk/agent-studio/{extensionId}/add-ons` returns
  `[{id, name, description, unlocked, priceLabel, purchaseStatus, trialEndsAt, cancelAt, purchaseUrl}]`.
- `POST /v1/aiservicedesk/agent-studio/{extensionId}/add-ons/refresh` re-reads the add-ons from the console and returns
  the same list. Any signed-in user can call it, so it is throttled to one console read every 30 seconds per backend
  instance; a call inside that window returns the current list without asking the console again.
- Both are also served under the original `/v1/aiservicedesk/extensions/{extensionId}/add-ons` — same handler. Code in an
  agent that must also run on a platform that predates the agent names should keep calling `extensions/`.

If neither answers, show "Add-ons unavailable" rather than an error.
`samples/addon-demo/frontend/src/app/addon.service.ts` shows the token with the HTTP fallback in one place.

## Purchase links

`purchaseUrl` is where an administrator buys the add-on in the console. It is empty when checkout is disabled, and
the SDK and the token both report that as null. Only `http` and `https` links are passed on; anything else is
dropped and reported as null. Show the Buy button only on locked add-ons.

With the token, call `openPurchase(id)` from the click handler. It opens the tab inside the click, so popup blockers
allow it, and refreshes once the user returns to the window, so the token's add-on list updates without waiting for
the next check-in. If the page shows state from its own backend route, re-read that route when the window gets focus
back too.

Without the token, open a blank window synchronously in the click, then set its location once the link is fetched
(`const tab = window.open('', '_blank'); … tab.location.href = url`), and call `refresh()` when the window gets focus
back. Opening the tab only after the HTTP response arrives is outside the click and is often blocked.
`samples/addon-demo/frontend/src/app/addon-demo.component.ts` (`buy`) does both.

## The sample agents

`samples/` holds six small agents that exercise this against a local stack (see
[Pointing at a console other than production](configuration.md#pointing-at-a-console-other-than-production)). Build each with
`./scripts/build-extension.sh samples/<name>`.

| Agent (`duplo.samples.…`) | What it is |
| --- | --- |
| `addon-demo` | Has add-ons. `GET …/environment/extensions/addon-demo/features` returns `[{addOnId, name, unlocked, purchaseStatus, trialEndsAt, cancelAt}]` for every add-on `IAgentAddOns.List()` reports, and its page lists each as Locked, Unlocked, "Trial until Dec 9, 2026" or "Ends …" from that route alone, with a Buy button on locked ones. |
| `dep-demo` | Depends on `dep-free` (hard, free) and `dep-paid` (soft, paid). |
| `dep-free` | Free, hard dependency of `dep-demo`. Depends on `dep-base` (hard, free). |
| `dep-base` | Free, hard dependency of `dep-free`. |
| `dep-paid` | Paid. Soft dependency of `dep-demo`, hard dependency of `dep-hard-demo`. |
| `dep-hard-demo` | Depends on `dep-paid` (hard). |

The dependency graph and the add-ons are set up in the console against these manifest ids; the agents themselves only
load and show a page naming themselves, apart from `addon-demo`.
