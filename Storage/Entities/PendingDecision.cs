using System.Text.Json;
using Storage.Enums;

namespace Storage.Entities;

public sealed class PendingDecision
{
    public long Id { get; set; }
    public long GameId { get; set; }
    public long EffectId { get; set; }
    public long PlayerId { get; set; }
    public required string Kind { get; set; }
    public JsonDocument AllowedChoices { get; set; } = JsonDocument.Parse("[]");
    public required string DefaultChoice { get; set; }
    public DateTimeOffset DeadlineAt { get; set; }
    public PendingStatus Status { get; set; }
    public DateTimeOffset? ResolvedAt { get; set; }
    public JsonDocument Payload { get; set; } = JsonDocument.Parse("{}");
    public int QueuePosition { get; set; }
    public string? Choice { get; set; }
    public long? ChosenCardInstanceId { get; set; }
}

