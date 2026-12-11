namespace Storage.Enums;

public enum GameStatus { Waiting, Active, Finished, Cancelled }
public enum PlayerRole { Shogun, Samurai, Ninja, Ronin }
public enum CardType { Weapon, Action, Property }
public enum CardLocation { Deck, Hand, Table, Resolving, Discard }
public enum TurnPhase { Recover, Draw, Play, WaitingReaction, Discard, Finished }
public enum PendingStatus { Pending, Active, Resolved, Expired, Cancelled }

