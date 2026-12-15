using Duplo.Ai.DataManagement.AccessControl;
using Duplo.Ai.DataManagement.Controllers.User.Resource;
using Duplo.Ai.Model;
using Duplo.Ai.Model.Interfaces;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging;

namespace Duplo.Extension.AddonDemo;

/// <summary>Workspace-scoped CRUD + status/results for the Add-on Demo resource.</summary>
[ApiController]
[Route("v1/aiservicedesk/user/data/workspaces/{workspaceId}/environment/extensions/addon-demos")]
[AccessControl(Parent = typeof(Workspace), ParentIdProperty = "OwnerWorkspaceId")]
public class AddonDemosController : ResourcesController<AddonDemo, AddonDemoSpec, AddonDemoResult>
{
    public AddonDemosController(IEntityService<AddonDemo> service, ILogger<AddonDemosController> logger)
        : base(service, logger)
    {
    }
}
