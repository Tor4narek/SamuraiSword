using Storage.Enums;

namespace Storage.Entities;

public sealed class PlayerSession
{
    public long Id { get; set; }
    public long GameId { get; set; }
    public long UserId { get; set; }
    public long? CharacterId { get; set; }
    public PlayerRole? Role { get; set; }
    public string? RoleVariant { get; set; }
    public short SeatPosition { get; set; }
    public short HonorTokens { get; set; }
    public short ResilienceCurrent { get; set; }
    public bool IsRevealed { get; set; }
    public bool IsReacted { get; set; }
    public bool IsActive { get; set; }
    public bool ControllerReady { get; set; }
    public DateTimeOffset JoinedAt { get; set; }
    public GameSession Game { get; set; } = null!;
    public User User { get; set; } = null!;
    public Character? Character { get; set; }
    public ICollection<CardInstance> Cards { get; set; } = [];
}

