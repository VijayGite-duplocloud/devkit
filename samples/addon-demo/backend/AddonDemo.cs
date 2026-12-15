using Duplo.Ai.DataManagement.Interfaces;
using Duplo.Ai.DataManagement.Services;
using Duplo.Ai.Model.Attributes;
using Duplo.Ai.Model.Interfaces;
using Duplo.Ai.Model.Resource;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using MongoDB.Bson.Serialization.Attributes;

namespace Duplo.Extension.AddonDemo;

// The smallest typed resource the loader accepts (same shape as samples/helloworld). It exists so the extension
// has a resource type and a menu entry; the real logic is the features endpoint (AddonDemoFeaturesController) that reads IAgentAddOns.

/// <summary>User-supplied inputs.</summary>
[BsonIgnoreExtraElements]
public class AddonDemoSpec : BaseSpec
{
    public string? Note { get; set; }
}

/// <summary>Outputs the provisioning skill writes back.</summary>
[BsonIgnoreExtraElements]
public class AddonDemoResult : BaseResult
{
    public string? Message { get; set; }
}

/// <summary>The entity, in its own Mongo collection.</summary>
[BsonCollection("extension_addon_demos")]
[BsonIgnoreExtraElements]
public class AddonDemo : ResourceBase<AddonDemoSpec, AddonDemoResult>
{
    public override string GetTicketOriginType() => "AddonDemo";
    public override string GetTicketOriginSubType() => "addon-demo";
}

public class AddonDemoHooks : DefaultEntityHooks<AddonDemo>
{
}

public class AddonDemoService : ResourceServiceBase<AddonDemo, AddonDemoSpec, AddonDemoResult>
{
    public AddonDemoService(
        IRepository<AddonDemo> repository,
        ILogger<AddonDemoService> logger,
        IServiceScopeFactory scopeFactory,
        IHttpContextAccessor httpContextAccessor)
        : base(repository, logger, scopeFactory, httpContextAccessor)
    {
    }
}
