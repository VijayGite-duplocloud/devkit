using Duplo.Ai.DataManagement.Interfaces;
using Duplo.Ai.DataManagement.Services;
using Duplo.Ai.Model.Attributes;
using Duplo.Ai.Model.Interfaces;
using Duplo.Ai.Model.Resource;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using MongoDB.Bson.Serialization.Attributes;

namespace Duplo.Extension.DepFree;

// The smallest typed resource the loader accepts (same shape as samples/helloworld). It exists so the extension
// has a resource type and a menu entry; it only needs to load and name itself. Declared in the console as a free hard dependency of dep-demo, depending on dep-base.

/// <summary>User-supplied inputs.</summary>
[BsonIgnoreExtraElements]
public class DepFreeSpec : BaseSpec
{
    public string? Note { get; set; }
}

/// <summary>Outputs the provisioning skill writes back.</summary>
[BsonIgnoreExtraElements]
public class DepFreeResult : BaseResult
{
    public string? Message { get; set; }
}

/// <summary>The entity, in its own Mongo collection.</summary>
[BsonCollection("extension_dep_frees")]
[BsonIgnoreExtraElements]
public class DepFree : ResourceBase<DepFreeSpec, DepFreeResult>
{
    public override string GetTicketOriginType() => "DepFree";
    public override string GetTicketOriginSubType() => "dep-free";
}

public class DepFreeHooks : DefaultEntityHooks<DepFree>
{
}

public class DepFreeService : ResourceServiceBase<DepFree, DepFreeSpec, DepFreeResult>
{
    public DepFreeService(
        IRepository<DepFree> repository,
        ILogger<DepFreeService> logger,
        IServiceScopeFactory scopeFactory,
        IHttpContextAccessor httpContextAccessor)
        : base(repository, logger, scopeFactory, httpContextAccessor)
    {
    }
}
