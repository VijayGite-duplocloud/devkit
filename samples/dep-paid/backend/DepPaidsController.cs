using Duplo.Ai.DataManagement.AccessControl;
using Duplo.Ai.DataManagement.Controllers.User.Resource;
using Duplo.Ai.Model;
using Duplo.Ai.Model.Interfaces;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging;

namespace Duplo.Extension.DepPaid;

/// <summary>Workspace-scoped CRUD + status/results for the Dependency Paid resource.</summary>
[ApiController]
[Route("v1/aiservicedesk/user/data/workspaces/{workspaceId}/environment/extensions/dep-paids")]
[AccessControl(Parent = typeof(Workspace), ParentIdProperty = "OwnerWorkspaceId")]
public class DepPaidsController : ResourcesController<DepPaid, DepPaidSpec, DepPaidResult>
{
    public DepPaidsController(IEntityService<DepPaid> service, ILogger<DepPaidsController> logger)
        : base(service, logger)
    {
    }
}
