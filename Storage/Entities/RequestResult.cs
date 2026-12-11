using System.Text.Json;

namespace Storage.Entities;

public sealed class RequestResult
{
    public long Id { get; set; }
    public long UserId { get; set; }
    public Guid IdempotencyKey { get; set; }
    public long? GameId { get; set; }
    public required string OperationCode { get; set; }
    public required string InputHash { get; set; }
    public JsonDocument ResultJson { get; set; } = JsonDocument.Parse("{}");
    public DateTimeOffset CreatedAt { get; set; }
}

