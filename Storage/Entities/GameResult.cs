using System.Text.Json;

namespace Storage.Entities;

public sealed class GameResult
{
    public long GameId { get; set; }
    public required string Reason { get; set; }
    public string? WinnerTeam { get; set; }
    public JsonDocument ScoresJson { get; set; } = JsonDocument.Parse("{}");
    public DateTimeOffset FinishedAt { get; set; }
}
