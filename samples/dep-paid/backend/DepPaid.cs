using Duplo.Ai.DataManagement.Interfaces;
using Duplo.Ai.DataManagement.Services;
using Duplo.Ai.Model.Attributes;
using Duplo.Ai.Model.Interfaces;
using Duplo.Ai.Model.Resource;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using MongoDB.Bson.Serialization.Attributes;

namespace Duplo.Extension.DepPaid;

// The smallest typed resource the loader accepts (same shape as samples/helloworld). It exists so the extension
// has a resource type and a menu entry; it only needs to load and name itself. Declared in the console as a paid dependency of dep-demo (soft) and dep-hard-demo (hard).

/// <summary>User-supplied inputs.</summary>
[BsonIgnoreExtraElements]
public class DepPaidSpec : BaseSpec
{
    public string? Note { get; set; }
}

/// <summary>Outputs the provisioning skill writes back.</summary>
[BsonIgnoreExtraElements]
public class DepPaidResult : BaseResult
{
    public string? Message { get; set; }
}

/// <summary>The entity, in its own Mongo collection.</summary>
[BsonCollection("extension_dep_paids")]
[BsonIgnoreExtraElements]
public class DepPaid : ResourceBase<DepPaidSpec, DepPaidResult>
{
    public override string GetTicketOriginType() => "DepPaid";
    public override string GetTicketOriginSubType() => "dep-paid";
}

public class DepPaidHooks : DefaultEntityHooks<DepPaid>
{
}

public class DepPaidService : ResourceServiceBase<DepPaid, DepPaidSpec, DepPaidResult>
{
    public DepPaidService(
        IRepository<DepPaid> repository,
        ILogger<DepPaidService> logger,
        IServiceScopeFactory scopeFactory,
        IHttpContextAccessor httpContextAccessor)
        : base(repository, logger, scopeFactory, httpContextAccessor)
    {
    }
}
