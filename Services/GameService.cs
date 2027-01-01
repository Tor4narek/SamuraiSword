using System.Text.Json;

namespace Services;

public sealed class GameTimerSettings
{
    public int ActionSeconds { get; init; } = 60;
    public int ReactionSeconds { get; init; } = 20;
}

public sealed class GameService(ProcedureRepository procedures, GameTimerSettings timers)
{
    private async Task<JsonElement> Required(string name, CancellationToken ct, params Npgsql.NpgsqlParameter[] parameters) =>
        (await procedures.CallAsync(name, ct, parameters))
        ?? throw new InvalidOperationException($"Procedure {name} returned no result.");

    public Task<JsonElement> ListGamesAsync(string status, int limit, int offset, CancellationToken ct) =>
        Required("game_api.list_games", ct, ProcedureRepository.Text(status), ProcedureRepository.Integer(limit), ProcedureRepository.Integer(offset));
    public Task<JsonElement?> FindByCodeAsync(string code, CancellationToken ct) =>
        procedures.CallAsync("game_api.find_game_by_code", ct, ProcedureRepository.Varchar(code));
    public Task<JsonElement> CreateAsync(long userId, short maxPlayers, bool isPrivate, int? actionSeconds, int? reactionSeconds, string mode, CancellationToken ct) =>
        Required("game_api.create_game", ct, ProcedureRepository.Bigint(userId), ProcedureRepository.Smallint(maxPlayers),
            ProcedureRepository.Integer(actionSeconds ?? timers.ActionSeconds), ProcedureRepository.Integer(reactionSeconds ?? timers.ReactionSeconds),
            ProcedureRepository.Boolean(isPrivate), ProcedureRepository.Text(mode));
    public Task<JsonElement> JoinAsync(long gameId, long userId, CancellationToken ct) =>
        Required("game_api.join_game", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId),
            ProcedureRepository.Text(null));
    public Task<JsonElement> JoinByCodeAsync(string code, long userId, CancellationToken ct) =>
        Required("game_api.join_game_by_code", ct, ProcedureRepository.Text(code), ProcedureRepository.Bigint(userId));
    public Task<JsonElement> StartAsync(long gameId, long userId, CancellationToken ct) =>
        Required("game_api.start_game", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId));
    public Task<JsonElement> LeaveAsync(long gameId, long userId, CancellationToken ct) =>
        Required("game_api.leave_lobby", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId));
    public Task<JsonElement> GetStateAsync(long gameId, long userId, CancellationToken ct) =>
        Required("game_api.get_state", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId));
    public Task<JsonElement> GetTableStateAsync(long gameId, long userId, CancellationToken ct) =>
        Required("game_api.get_table_state", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId));
    public Task<JsonElement> SetControllerReadyAsync(long gameId, long userId, bool ready, CancellationToken ct) =>
        Required("game_api.set_controller_ready", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId), ProcedureRepository.Boolean(ready));
    public Task<JsonElement> GetResultAsync(long gameId, long userId, CancellationToken ct) =>
        Required("game_api.get_result", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId));
    public Task<JsonElement> ListMyGamesAsync(long userId, string status, int limit, int offset, CancellationToken ct) =>
        Required("game_api.list_my_games", ct, ProcedureRepository.Bigint(userId), ProcedureRepository.Text(status), ProcedureRepository.Integer(limit), ProcedureRepository.Integer(offset));
    public Task<JsonElement> PlayWeaponAsync(long gameId, long userId, long cardId, long targetId, CancellationToken ct) =>
        Required("game_api.play_weapon", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId), ProcedureRepository.Bigint(cardId), ProcedureRepository.Bigint(targetId));
    public Task<JsonElement> PlayActionAsync(long gameId, long userId, long cardId, long? targetId, string? zone, long? targetCardId, CancellationToken ct) =>
        Required("game_api.play_action_card", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId), ProcedureRepository.Bigint(cardId), ProcedureRepository.Bigint(targetId), ProcedureRepository.Text(zone), ProcedureRepository.Bigint(targetCardId));
    public Task<JsonElement> PlayPropertyAsync(long gameId, long userId, long cardId, CancellationToken ct) =>
        Required("game_api.play_property", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId), ProcedureRepository.Bigint(cardId));
    public Task<JsonElement> ResolveDecisionAsync(long gameId, long userId, long decisionId, string choice, long? cardId, CancellationToken ct) =>
        Required("game_api.resolve_decision", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId), ProcedureRepository.Bigint(decisionId), ProcedureRepository.Text(choice), ProcedureRepository.Bigint(cardId));
    public Task<JsonElement> EndTurnAsync(long gameId, long userId, CancellationToken ct) =>
        Required("game_api.end_turn", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId));
    public Task<JsonElement> DiscardAsync(long gameId, long userId, long[] cardIds, CancellationToken ct) =>
        Required("game_api.discard_cards", ct, ProcedureRepository.Bigint(gameId), ProcedureRepository.Bigint(userId), ProcedureRepository.BigintArray(cardIds));
    public Task<JsonElement> ProcessTimeoutsAsync(int batchLimit, CancellationToken ct) =>
        Required("game_api.process_timeouts", ct, ProcedureRepository.Integer(batchLimit));
}
