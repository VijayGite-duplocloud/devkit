using Duplo.Ai.DataManagement.Interfaces;
using Duplo.Ai.DataManagement.Services;
using Duplo.Ai.Model.Attributes;
using Duplo.Ai.Model.Interfaces;
using Duplo.Ai.Model.Resource;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using MongoDB.Bson.Serialization.Attributes;

namespace Duplo.Extension.DepBase;

// The smallest typed resource the loader accepts (same shape as samples/helloworld). It exists so the extension
// has a resource type and a menu entry; it only needs to load and name itself. Declared in the console as a free hard dependency of dep-free.

/// <summary>User-supplied inputs.</summary>
[BsonIgnoreExtraElements]
public class DepBaseSpec : BaseSpec
{
    public string? Note { get; set; }
}

/// <summary>Outputs the provisioning skill writes back.</summary>
[BsonIgnoreExtraElements]
public class DepBaseResult : BaseResult
{
    public string? Message { get; set; }
}

/// <summary>The entity, in its own Mongo collection.</summary>
[BsonCollection("extension_dep_bases")]
[BsonIgnoreExtraElements]
public class DepBase : ResourceBase<DepBaseSpec, DepBaseResult>
{
    public override string GetTicketOriginType() => "DepBase";
    public override string GetTicketOriginSubType() => "dep-base";
}

public class DepBaseHooks : DefaultEntityHooks<DepBase>
{
}

public class DepBaseService : ResourceServiceBase<DepBase, DepBaseSpec, DepBaseResult>
{
    public DepBaseService(
        IRepository<DepBase> repository,
        ILogger<DepBaseService> logger,
        IServiceScopeFactory scopeFactory,
        IHttpContextAccessor httpContextAccessor)
        : base(repository, logger, scopeFactory, httpContextAccessor)
    {
    }
}
