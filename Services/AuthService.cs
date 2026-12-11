using System.Text.Json;
using Microsoft.AspNetCore.Identity;

namespace Services;

public sealed record UserProfile(long Id, string Login, string Name, DateTimeOffset CreatedAt);
public sealed record AuthSession(UserProfile User, JsonElement Games, bool GamesLoadFailed);

public sealed class AuthService(ProcedureRepository procedures)
{
    private readonly PasswordHasher<object> _hasher = new();

    public async Task<AuthSession> RegisterAsync(string login, string name, string password, CancellationToken ct)
    {
        ValidateLogin(login);
        if (string.IsNullOrWhiteSpace(name) || name.Trim().Length > 30) throw new ArgumentException("Name must contain 1 to 30 characters.");
        ValidatePassword(password);
        var hash = _hasher.HashPassword(new object(), password);
        var user = await procedures.CallAsync("auth_api.register_user", ct,
            ProcedureRepository.Text(login), ProcedureRepository.Text(name), ProcedureRepository.Text(hash));
        return await WithGamesAsync(ParseUser(user), ct);
    }

    public async Task<AuthSession?> LoginAsync(string login, string password, CancellationToken ct)
    {
        ValidateLogin(login);
        if (string.IsNullOrEmpty(password)) throw new ArgumentException("Password is required.");
        var data = await procedures.CallAsync("auth_api.get_login_data", ct, ProcedureRepository.Text(login));
        if (data is null) return null;
        var result = _hasher.VerifyHashedPassword(new object(), data.Value.GetProperty("passwordHash").GetString()!, password);
        if (result == PasswordVerificationResult.Failed) return null;
        return await WithGamesAsync(ParseUser(data), ct);
    }

    public async Task<JsonElement> GetProfileAsync(long actorUserId, CancellationToken ct) =>
        (await procedures.CallAsync("auth_api.get_profile", ct, ProcedureRepository.Bigint(actorUserId)))!.Value;

    private async Task<AuthSession> WithGamesAsync(UserProfile user, CancellationToken ct)
    {
        try
        {
            var result = await procedures.CallAsync("game_api.list_games", ct,
                ProcedureRepository.Text("waiting"), ProcedureRepository.Integer(20), ProcedureRepository.Integer(0));
            return new AuthSession(user, result!.Value.GetProperty("items").Clone(), false);
        }
        catch (Exception) when (!ct.IsCancellationRequested)
        {
            using var empty = JsonDocument.Parse("[]");
            return new AuthSession(user, empty.RootElement.Clone(), true);
        }
    }

    private static UserProfile ParseUser(JsonElement? user)
    {
        if (user is null) throw new InvalidOperationException("User procedure returned no result.");
        var data = user.Value;
        return new UserProfile(
            data.GetProperty("id").GetInt64(),
            data.GetProperty("login").GetString()!,
            data.GetProperty("name").GetString()!,
            data.GetProperty("createdAt").GetDateTimeOffset());
    }

    private static void ValidateLogin(string login)
    {
        if (string.IsNullOrWhiteSpace(login) || login.Trim().Length is < 3 or > 30)
            throw new ArgumentException("Login must contain 3 to 30 characters.");
    }

    private static void ValidatePassword(string password)
    {
        if (string.IsNullOrWhiteSpace(password) || password.Length is < 8 or > 128)
            throw new ArgumentException("Password must contain 8 to 128 characters.");
    }
}

