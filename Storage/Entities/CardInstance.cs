using Storage.Enums;

namespace Storage.Entities;

public sealed class CardInstance
{
    public long Id { get; set; }
    public long GameId { get; set; }
    public long CardId { get; set; }
    public long? HolderPlayerId { get; set; }
    public CardLocation Location { get; set; }
    public long? DiscardOrder { get; set; }
    public int? Position { get; set; }
    public GameSession Game { get; set; } = null!;
    public Card Card { get; set; } = null!;
    public PlayerSession? HolderPlayer { get; set; }
}

