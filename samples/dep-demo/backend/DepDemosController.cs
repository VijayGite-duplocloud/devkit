using Duplo.Ai.DataManagement.AccessControl;
using Duplo.Ai.DataManagement.Controllers.User.Resource;
using Duplo.Ai.Model;
using Duplo.Ai.Model.Interfaces;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging;

namespace Duplo.Extension.DepDemo;

/// <summary>Workspace-scoped CRUD + status/results for the Dependency Demo resource.</summary>
[ApiController]
[Route("v1/aiservicedesk/user/data/workspaces/{workspaceId}/environment/extensions/dep-demos")]
[AccessControl(Parent = typeof(Workspace), ParentIdProperty = "OwnerWorkspaceId")]
public class DepDemosController : ResourcesController<DepDemo, DepDemoSpec, DepDemoResult>
{
    public DepDemosController(IEntityService<DepDemo> service, ILogger<DepDemosController> logger)
        : base(service, logger)
    {
    }
}
