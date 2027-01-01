using System.Text.Json.Serialization;

namespace SamuraiSwordAPI;

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record RegisterRequest(string Login, string Name, string Password);
[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record LoginRequest(string Login, string Password);
[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record CreateGameRequest(short MaxPlayers, bool IsPrivate = false, int? ActionSeconds = null, int? ReactionSeconds = null, GameMode Mode = GameMode.Classic);
[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record ControllerReadyRequest(bool? Ready);
[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record WeaponRequest(long CardInstanceId, long TargetPlayerId);
[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record ActionRequest(long CardInstanceId, long? TargetPlayerId, CardTargetZone? TargetZone, long? TargetCardInstanceId);
[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record PropertyRequest(long CardInstanceId);
[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record DecisionRequest(DecisionChoice Choice, long? CardInstanceId);
[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record DiscardRequest(long[] CardInstanceIds);

// Public wire values for request bodies and game state. PostgreSQL keeps its own
// storage enums; these describe only the HTTP contract.
public enum GameMode { Classic, SharedTable }
public enum CardTargetZone { Hand, Table }
public enum DecisionChoice { Parry, Accept, DiscardWeapon }
public enum PublicGameStatus { Waiting, Active, Finished, Cancelled }
public enum PublicTurnPhase { Recover, Draw, Play, WaitingReaction, Discard, Finished }
public enum PublicCardType { Weapon, Action, Property }
public enum PublicRole { Shogun, Samurai, Ninja, Ronin }
public enum PublicCardLocation { Deck, Hand, Table, Resolving, Discard }
public enum PublicPendingStatus { Pending, Active, Resolved, Expired, Cancelled }
public enum PublicDecisionKind { WeaponReaction, BattleCry, Jujutsu }
public enum PublicActionEffect { BattleCry, Jujutsu, Rest, Trick, Geisha, TeaCeremony, Parry }
public enum PublicPropertyEffect { FastDraw, Focus, Armor }
public enum PublicWeaponEffect { Bo, Daikyu, Naginata, Nodachi, Shuriken, Wakizashi }

public static class ApiEnumValues
{
    public static string ToWireValue(this CardTargetZone value) => value switch
    {
        CardTargetZone.Hand => "hand",
        CardTargetZone.Table => "table",
        _ => throw new ArgumentOutOfRangeException(nameof(value))
    };

    public static string ToWireValue(this DecisionChoice value) => value switch
    {
        DecisionChoice.Parry => "parry",
        DecisionChoice.Accept => "accept",
        DecisionChoice.DiscardWeapon => "discard_weapon",
        _ => throw new ArgumentOutOfRangeException(nameof(value))
    };
}
