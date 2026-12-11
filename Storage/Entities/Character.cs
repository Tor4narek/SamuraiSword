namespace Storage.Entities;

public sealed class Character
{
    public long Id { get; set; }
    public required string Name { get; set; }
    public short BaseResilience { get; set; }
    public required string AbilityCode { get; set; }
    public required string AbilityDescription { get; set; }
    public ICollection<PlayerSession> PlayerSessions { get; set; } = [];
}

