using Duplo.Ai.DataManagement.Interfaces;
using Duplo.Ai.DataManagement.Services;
using Duplo.Ai.Model.Attributes;
using Duplo.Ai.Model.Interfaces;
using Duplo.Ai.Model.Resource;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using MongoDB.Bson.Serialization.Attributes;

namespace Duplo.Extension.DepDemo;

// The smallest typed resource the loader accepts (same shape as samples/helloworld). It exists so the extension
// has a resource type and a menu entry; it only needs to load and name itself. Declared in the console as depending on dep-free (hard) and dep-paid (soft).

/// <summary>User-supplied inputs.</summary>
[BsonIgnoreExtraElements]
public class DepDemoSpec : BaseSpec
{
    public string? Note { get; set; }
}

/// <summary>Outputs the provisioning skill writes back.</summary>
[BsonIgnoreExtraElements]
public class DepDemoResult : BaseResult
{
    public string? Message { get; set; }
}

/// <summary>The entity, in its own Mongo collection.</summary>
[BsonCollection("extension_dep_demos")]
[BsonIgnoreExtraElements]
public class DepDemo : ResourceBase<DepDemoSpec, DepDemoResult>
{
    public override string GetTicketOriginType() => "DepDemo";
    public override string GetTicketOriginSubType() => "dep-demo";
}

public class DepDemoHooks : DefaultEntityHooks<DepDemo>
{
}

public class DepDemoService : ResourceServiceBase<DepDemo, DepDemoSpec, DepDemoResult>
{
    public DepDemoService(
        IRepository<DepDemo> repository,
        ILogger<DepDemoService> logger,
        IServiceScopeFactory scopeFactory,
        IHttpContextAccessor httpContextAccessor)
        : base(repository, logger, scopeFactory, httpContextAccessor)
    {
    }
}
