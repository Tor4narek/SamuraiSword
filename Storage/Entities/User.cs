namespace Storage.Entities;

public sealed class User
{
    public long Id { get; set; }
    public required string Login { get; set; }
    public required string Name { get; set; }
    public required string PasswordHash { get; set; }
    public DateTimeOffset CreatedAt { get; set; }
    public ICollection<GameSession> HostedGames { get; set; } = [];
    public ICollection<PlayerSession> PlayerSessions { get; set; } = [];
}

