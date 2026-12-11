using Storage.Enums;

namespace Storage.Entities;

public sealed class Card
{
    public long Id { get; set; }
    public required string Name { get; set; }
    public string? Description { get; set; }
    public CardType Type { get; set; }
    public required string EffectCode { get; set; }
    public short CopyCount { get; set; }
    public CardWeapon? Weapon { get; set; }
    public ICollection<CardInstance> Instances { get; set; } = [];
}

