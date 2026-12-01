using Duplo.Ai.DataManagement.AccessControl;
using Duplo.Ai.DataManagement.Controllers.User.Resource;
using Duplo.Ai.Model;
using Duplo.Ai.Model.Interfaces;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging;

namespace Duplo.Extension.DepHardDemo;

/// <summary>Workspace-scoped CRUD + status/results for the Dependency Hard Demo resource.</summary>
[ApiController]
[Route("v1/aiservicedesk/user/data/workspaces/{workspaceId}/environment/extensions/dep-hard-demos")]
[AccessControl(Parent = typeof(Workspace), ParentIdProperty = "OwnerWorkspaceId")]
public class DepHardDemosController : ResourcesController<DepHardDemo, DepHardDemoSpec, DepHardDemoResult>
{
    public DepHardDemosController(IEntityService<DepHardDemo> service, ILogger<DepHardDemosController> logger)
        : base(service, logger)
    {
    }
}
