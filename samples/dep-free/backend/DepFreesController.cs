using Duplo.Ai.DataManagement.AccessControl;
using Duplo.Ai.DataManagement.Controllers.User.Resource;
using Duplo.Ai.Model;
using Duplo.Ai.Model.Interfaces;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging;

namespace Duplo.Extension.DepFree;

/// <summary>Workspace-scoped CRUD + status/results for the Dependency Free resource.</summary>
[ApiController]
[Route("v1/aiservicedesk/user/data/workspaces/{workspaceId}/environment/extensions/dep-frees")]
[AccessControl(Parent = typeof(Workspace), ParentIdProperty = "OwnerWorkspaceId")]
public class DepFreesController : ResourcesController<DepFree, DepFreeSpec, DepFreeResult>
{
    public DepFreesController(IEntityService<DepFree> service, ILogger<DepFreesController> logger)
        : base(service, logger)
    {
    }
}
