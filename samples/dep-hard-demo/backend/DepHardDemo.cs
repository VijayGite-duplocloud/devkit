using Duplo.Ai.DataManagement.Interfaces;
using Duplo.Ai.DataManagement.Services;
using Duplo.Ai.Model.Attributes;
using Duplo.Ai.Model.Interfaces;
using Duplo.Ai.Model.Resource;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using MongoDB.Bson.Serialization.Attributes;

namespace Duplo.Extension.DepHardDemo;

// The smallest typed resource the loader accepts (same shape as samples/helloworld). It exists so the extension
// has a resource type and a menu entry; it only needs to load and name itself. Declared in the console as hard-depending on dep-paid.

/// <summary>User-supplied inputs.</summary>
[BsonIgnoreExtraElements]
public class DepHardDemoSpec : BaseSpec
{
    public string? Note { get; set; }
}

/// <summary>Outputs the provisioning skill writes back.</summary>
[BsonIgnoreExtraElements]
public class DepHardDemoResult : BaseResult
{
    public string? Message { get; set; }
}

/// <summary>The entity, in its own Mongo collection.</summary>
[BsonCollection("extension_dep_hard_demos")]
[BsonIgnoreExtraElements]
public class DepHardDemo : ResourceBase<DepHardDemoSpec, DepHardDemoResult>
{
    public override string GetTicketOriginType() => "DepHardDemo";
    public override string GetTicketOriginSubType() => "dep-hard-demo";
}

public class DepHardDemoHooks : DefaultEntityHooks<DepHardDemo>
{
}

public class DepHardDemoService : ResourceServiceBase<DepHardDemo, DepHardDemoSpec, DepHardDemoResult>
{
    public DepHardDemoService(
        IRepository<DepHardDemo> repository,
        ILogger<DepHardDemoService> logger,
        IServiceScopeFactory scopeFactory,
        IHttpContextAccessor httpContextAccessor)
        : base(repository, logger, scopeFactory, httpContextAccessor)
    {
    }
}
