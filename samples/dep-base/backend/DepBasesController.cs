using Duplo.Ai.DataManagement.AccessControl;
using Duplo.Ai.DataManagement.Controllers.User.Resource;
using Duplo.Ai.Model;
using Duplo.Ai.Model.Interfaces;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging;

namespace Duplo.Extension.DepBase;

/// <summary>Workspace-scoped CRUD + status/results for the Dependency Base resource.</summary>
[ApiController]
[Route("v1/aiservicedesk/user/data/workspaces/{workspaceId}/environment/extensions/dep-bases")]
[AccessControl(Parent = typeof(Workspace), ParentIdProperty = "OwnerWorkspaceId")]
public class DepBasesController : ResourcesController<DepBase, DepBaseSpec, DepBaseResult>
{
    public DepBasesController(IEntityService<DepBase> service, ILogger<DepBasesController> logger)
        : base(service, logger)
    {
    }
}
