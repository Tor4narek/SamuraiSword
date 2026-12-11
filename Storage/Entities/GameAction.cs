using System.Text.Json;

namespace Storage.Entities;

public sealed class GameAction
{
    public long Id { get; set; }
    public long GameId { get; set; }
    public long? TurnId { get; set; }
    public long? PlayerId { get; set; }
    public required string Type { get; set; }
    public JsonDocument Payload { get; set; } = JsonDocument.Parse("{}");
    public DateTimeOffset CreatedAt { get; set; }
}

