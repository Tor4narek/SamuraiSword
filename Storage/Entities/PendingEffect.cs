using System.Text.Json;
using Storage.Enums;

namespace Storage.Entities;

public sealed class PendingEffect
{
    public long Id { get; set; }
    public long GameId { get; set; }
    public long SourcePlayerId { get; set; }
    public long? CardInstanceId { get; set; }
    public required string EffectCode { get; set; }
    public JsonDocument Payload { get; set; } = JsonDocument.Parse("{}");
    public PendingStatus Status { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset? ResolvedAt { get; set; }
}

