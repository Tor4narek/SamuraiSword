using Storage.Enums;

namespace Storage.Entities;

public sealed class Turn
{
    public long Id { get; set; }
    public long GameId { get; set; }
    public long PlayerId { get; set; }
    public int TurnNumber { get; set; }
    public TurnPhase Phase { get; set; }
    public DateTimeOffset DeadlineAt { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public DateTimeOffset? EndedAt { get; set; }
    public short WeaponsPlayed { get; set; }
    public bool EndRequested { get; set; }
    public GameSession Game { get; set; } = null!;
    public PlayerSession Player { get; set; } = null!;
}

