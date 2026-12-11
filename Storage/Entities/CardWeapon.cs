namespace Storage.Entities;

public sealed class CardWeapon
{
    public long CardId { get; set; }
    public short AttackDifficulty { get; set; }
    public short Wounds { get; set; }
    public Card Card { get; set; } = null!;
}

