using Storage.Enums;

namespace Storage.Entities;

public sealed class GameSession
{
    public long Id { get; set; }
    public long HostUserId { get; set; }
    public required string JoinCode { get; set; }
    public bool IsPrivate { get; set; }
    public string Mode { get; set; } = "classic";
    public long StateVersion { get; set; }
    public DateTimeOffset StateChangedAt { get; set; }
    public GameStatus Status { get; set; }
    public short PlayerCount { get; set; }
    public short MaxPlayers { get; set; }
    public int TurnDurationSeconds { get; set; }
    public int ReactionDurationSeconds { get; set; }
    public required string RulesetCode { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset? StartedAt { get; set; }
    public DateTimeOffset? FinishedAt { get; set; }
    public User HostUser { get; set; } = null!;
    public ICollection<PlayerSession> Players { get; set; } = [];
    public ICollection<Turn> Turns { get; set; } = [];
    public ICollection<CardInstance> CardInstances { get; set; } = [];
}

