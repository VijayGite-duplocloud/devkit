using Duplo.Ai.DataManagement.AccessControl;
using Duplo.Ai.Studio.Extensibility;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Duplo.Extension.AddonDemo;

/// <summary>One feature of this agent, as the license in force grants it.</summary>
public record AddonFeature(Guid AddOnId, string Name, bool Unlocked);

/// <summary>
/// Reports this agent's paid add-ons and whether each one is unlocked. <see cref="IAgentAddOns"/> is resolved from the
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

    /// <summary>Every add-on of this agent, ordered by name. Locked while the console has not been reached recently.</summary>
    [HttpGet]
    public IActionResult Get(string workspaceId)
    {
        var features = _addOns.List()
            .OrderBy(a => a.Name, StringComparer.OrdinalIgnoreCase)
            .Select(a => new AddonFeature(a.Id, a.Name, a.Unlocked))
            .ToList();
        return Ok(features);
    }
}
