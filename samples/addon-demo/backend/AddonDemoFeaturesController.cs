using Duplo.Ai.DataManagement.AccessControl;
using Duplo.Ai.Studio.Extensibility;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Duplo.Extension.AddonDemo;

/// <summary>One feature of this agent, as the license in force grants it.</summary>
/// <param name="AddOnId">The add-on's id in the console.</param>
/// <param name="Name">Display name.</param>
/// <param name="Unlocked">Whether the license in force grants it right now.</param>
/// <param name="PurchaseStatus">The console's purchase status, such as "trialing" or "active"; null without a purchase.</param>
/// <param name="TrialEndsAt">When the free trial ends (UTC), while the add-on is on a trial.</param>
/// <param name="CancelAt">When a cancelled subscription ends (UTC), if it is set to end.</param>
public record AddonFeature(
    Guid AddOnId,
    string Name,
    bool Unlocked,
    string? PurchaseStatus,
    DateTime? TrialEndsAt,
    DateTime? CancelAt);

/// <summary>
/// Reports this agent's paid add-ons, whether each one is unlocked, and its trial or end date. <see cref="IAgentAddOns"/> is resolved from the
/// extension's own container and is bound to this agent's manifest id, so it only ever shows this agent's add-ons.
/// The add-ons are declared in the console, not in manifest.json; this sample reads them by name from
/// <see cref="IAgentAddOns.List"/> and hard-codes no ids. A real agent would gate its behaviour on
/// <see cref="IAgentAddOns.IsUnlocked"/> instead of just reporting it.
/// <list type="bullet">
///   <item>Plain <see cref="ControllerBase"/>, so it needs <c>[Authorize]</c> (the build gate checks) to run the tenant policy.</item>
///   <item><c>[AccessControl("workspaceId", AnchorNode = "Workspace")]</c> gates it on the caller's grant for the workspace.</item>
/// </list>
/// </summary>
[ApiController]
[Authorize]
[AccessControl("workspaceId", AnchorNode = "Workspace")]
[Route("v1/aiservicedesk/user/data/workspaces/{workspaceId}/environment/extensions/addon-demo/features")]
public class AddonDemoFeaturesController : ControllerBase
{
    private readonly IAgentAddOns _addOns;

    public AddonDemoFeaturesController(IAgentAddOns addOns)
    {
        _addOns = addOns;
    }

    /// <summary>
    /// Every add-on of this agent, ordered by name, with its purchase status, trial end and cancel date. Locked while
    /// the console has not been reached recently.
    /// </summary>
    [HttpGet]
    public IActionResult Get(string workspaceId)
    {
        var features = _addOns.List()
            .OrderBy(a => a.Name, StringComparer.OrdinalIgnoreCase)
            .Select(a => new AddonFeature(a.Id, a.Name, a.Unlocked, a.PurchaseStatus, a.TrialEndsAt, a.CancelAt))
            .ToList();
        return Ok(features);
    }
}
