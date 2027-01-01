using System.Security.Claims;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi;
using Npgsql;
using SamuraiSwordAPI;
using Services;
using Swashbuckle.AspNetCore.SwaggerGen;

var builder = WebApplication.CreateBuilder(args);
var gameTimers = builder.Configuration.GetSection("GameTimers").Get<GameTimerSettings>() ?? new GameTimerSettings();
if (gameTimers.ActionSeconds is < 1 or > 3600 || gameTimers.ReactionSeconds is < 1 or > 3600)
    throw new InvalidOperationException("GameTimers values must be between 1 and 3600 seconds.");
builder.Services.AddSingleton(gameTimers);
builder.Services.ConfigureHttpJsonOptions(options =>
    options.SerializerOptions.Converters.Add(new JsonStringEnumConverter(JsonNamingPolicy.SnakeCaseLower, allowIntegerValues: false)));
var connection = builder.Configuration["SAMURAI_APP_DB_CONNECTION"]
    ?? "Host=localhost;Port=5547;Database=samurai_sword;Username=samurai_app;Password=samurai_app";
builder.Services.AddSingleton(NpgsqlDataSource.Create(connection));
builder.Services.AddSingleton<ProcedureRepository>();
builder.Services.AddSingleton<AuthService>();
builder.Services.AddSingleton<GameService>();
builder.Services.AddSingleton<TokenService>();
builder.Services.AddHostedService<TimeoutWorker>();
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(options =>
{
    options.MapInboundClaims = false;
    var tokens = new TokenService(builder.Configuration);
    options.TokenValidationParameters = new TokenValidationParameters
    {
        ValidateIssuer = true, ValidIssuer = TokenService.Issuer,
        ValidateAudience = true, ValidAudience = TokenService.Audience,
        ValidateIssuerSigningKey = true, IssuerSigningKey = tokens.Key,
        ValidateLifetime = true, ClockSkew = TimeSpan.FromSeconds(15)
    };
});
builder.Services.AddAuthorization();
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy<string>("invite-codes", context => RateLimitPartition.GetFixedWindowLimiter(
        context.User.FindFirstValue("sub") ?? context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = 30, Window = TimeSpan.FromMinutes(1), QueueLimit = 0 }));
});
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen(options =>
{
    options.SchemaFilter<StringEnumSchemaFilter>();
    options.AddSecurityDefinition("Bearer", new OpenApiSecurityScheme
    {
        Type = SecuritySchemeType.Http,
        Scheme = "bearer",
        BearerFormat = "JWT",
        Description = "Скопируйте accessToken из ответа регистрации или входа. Вставьте только токен, без префикса Bearer: Swagger добавит его автоматически."
    });
    options.AddSecurityRequirement(document => new OpenApiSecurityRequirement
    {
        [new OpenApiSecuritySchemeReference("Bearer", document)] = []
    });
    options.DocumentFilter<ApiContractDocumentFilter>();
});

var app = builder.Build();
app.Use(async (context, next) =>
{
    try { await next(context); }
    catch (Exception ex)
    {
        if (context.Response.HasStarted) throw;
        var (status, code, message) = ex switch
        {
            PostgresException { SqlState: "42501" } pg => (403, "FORBIDDEN", pg.MessageText),
            PostgresException { SqlState: "P0002" } pg => (404, "NOT_FOUND", pg.MessageText),
            PostgresException { SqlState: "P0001" or "23505" } => (409, "CONFLICT", ((PostgresException)ex).MessageText),
            PostgresException { SqlState: "22023" or "23514" or "23503" } => (422, "INVALID_GAME_ACTION", ((PostgresException)ex).MessageText),
            ArgumentException => (400, "INVALID_REQUEST", ex.Message),
            JsonException => (400, "INVALID_JSON", "Malformed or unexpected JSON field."),
            BadHttpRequestException => (400, "INVALID_REQUEST", "Invalid request body."),
            UnauthorizedAccessException => (401, "UNAUTHORIZED", "Invalid access token."),
            _ => (500, "INTERNAL_ERROR", "An unexpected server error occurred.")
        };
        if (status == 500) app.Logger.LogError(ex, "Unhandled API error");
        context.Response.StatusCode = status;
        await context.Response.WriteAsJsonAsync(new { code, message });
    }
});
app.UseSwagger();
app.UseSwaggerUI();
app.UseAuthentication();
app.UseRateLimiter();
app.UseAuthorization();

app.MapGet("/health", () => Results.Ok(new { status = "ok" })).ExcludeFromDescription();

app.MapPost("/api/auth/register", async (RegisterRequest request, AuthService auth, TokenService tokens, CancellationToken ct) =>
    Results.Json(tokens.Issue(await auth.RegisterAsync(request.Login, request.Name, request.Password, ct)), statusCode: 201))
    .WithTags("Auth");
app.MapPost("/api/auth/login", async (LoginRequest request, AuthService auth, TokenService tokens, CancellationToken ct) =>
{
    var session = await auth.LoginAsync(request.Login, request.Password, ct);
    return session is null ? Results.Unauthorized() : Results.Ok(tokens.Issue(session));
}).WithTags("Auth");

var api = app.MapGroup("/api").RequireAuthorization();
api.MapGet("/me", async (HttpContext http, AuthService auth, CancellationToken ct) =>
    Results.Json(await auth.GetProfileAsync(Actor(http), ct))).WithTags("Profile");
api.MapGet("/me/games", async (HttpContext http, GameService games, string status, int? limit, int? offset, CancellationToken ct) =>
{
    var (l, o) = Pagination(limit, offset);
    if (status is not ("waiting" or "active" or "finished")) throw new ArgumentException("status must be waiting, active or finished.");
    return Results.Json(await games.ListMyGamesAsync(Actor(http), status, l, o, ct));
}).WithTags("Profile");
api.MapGet("/games", async (GameService games, string? status, int? limit, int? offset, CancellationToken ct) =>
{
    var (l, o) = Pagination(limit, offset);
    status ??= "waiting";
    if (status is not ("waiting" or "active" or "finished")) throw new ArgumentException("Invalid game status.");
    return Results.Json(await games.ListGamesAsync(status, l, o, ct));
}).WithTags("Games");
api.MapGet("/games/by-code/{joinCode}", async (string joinCode, GameService games, CancellationToken ct) =>
{
    if (joinCode.Length != 6) throw new ArgumentException("joinCode must contain 6 characters.");
    var game = await games.FindByCodeAsync(joinCode, ct);
    return game is null ? Results.NotFound(new { code = "NOT_FOUND", message = "Game not found." }) : Results.Json(game.Value);
}).WithTags("Games").RequireRateLimiting("invite-codes");

api.MapPost("/games", async (HttpContext http, CreateGameRequest body, GameService games, CancellationToken ct) =>
{
    if (body.MaxPlayers is < 4 or > 7) throw new ArgumentException("maxPlayers must be between 4 and 7.");
    if (body.ActionSeconds is < 1 or > 3600 || body.ReactionSeconds is < 1 or > 3600)
        throw new ArgumentException("actionSeconds and reactionSeconds must be between 1 and 3600.");
    return Results.Json(await games.CreateAsync(Actor(http), body.MaxPlayers, body.IsPrivate,
        body.ActionSeconds, body.ReactionSeconds, body.Mode == GameMode.SharedTable ? "shared_table" : "classic", ct), statusCode: 201);
}).WithTags("Games");

api.MapPost("/games/by-code/{joinCode}/join", async (string joinCode, HttpContext http, GameService games, CancellationToken ct) =>
{
    if (joinCode.Length != 6 || !joinCode.All(char.IsAsciiLetterOrDigit))
        throw new ArgumentException("joinCode must contain 6 letters or digits.");
    return Results.Json(await games.JoinByCodeAsync(joinCode, Actor(http), ct));
}).WithTags("Games").RequireRateLimiting("invite-codes");
api.MapPost("/games/{gameId:long}/join", async (long gameId, HttpContext http, GameService games, CancellationToken ct) =>
    Results.Json(await games.JoinAsync(Positive(gameId), Actor(http), ct))).WithTags("Games");
api.MapPost("/games/{gameId:long}/start", async (long gameId, HttpContext http, GameService games, CancellationToken ct) =>
    Results.Json(await games.StartAsync(Positive(gameId), Actor(http), ct))).WithTags("Games");
api.MapDelete("/games/{gameId:long}/players/me", async (long gameId, HttpContext http, GameService games, CancellationToken ct) =>
{
    await games.LeaveAsync(Positive(gameId), Actor(http), ct);
    return Results.NoContent();
}).WithTags("Games");
api.MapGet("/games/{gameId:long}/state", async (long gameId, HttpContext http, GameService games, CancellationToken ct) =>
{
    http.Response.Headers.CacheControl = "no-store";
    return Results.Json(await games.GetStateAsync(Positive(gameId), Actor(http), ct));
}).WithTags("Games");
api.MapGet("/games/{gameId:long}/table-state", async (long gameId, HttpContext http, GameService games, CancellationToken ct) =>
{
    http.Response.Headers.CacheControl = "no-store";
    return Results.Json(await games.GetTableStateAsync(Positive(gameId), Actor(http), ct));
}).WithTags("Games");
api.MapPut("/games/{gameId:long}/controller/ready", async (long gameId, ControllerReadyRequest body, HttpContext http, GameService games, CancellationToken ct) =>
{
    if (body.Ready is not bool ready) throw new ArgumentException("ready is required.");
    return Results.Json(await games.SetControllerReadyAsync(Positive(gameId), Actor(http), ready, ct));
}).WithTags("Games");
api.MapGet("/games/{gameId:long}/result", async (long gameId, HttpContext http, GameService games, CancellationToken ct) =>
    Results.Json(await games.GetResultAsync(Positive(gameId), Actor(http), ct))).WithTags("Games");

api.MapGet("/games/{gameId:long}/events", async (long gameId, HttpContext http, ProcedureRepository procedures, int? limit, int? offset, CancellationToken ct) =>
{
    var (l, o) = Pagination(limit, offset);
    return Results.Json(await procedures.CallAsync("game_api.list_events", ct,
        ProcedureRepository.Bigint(Positive(gameId)), ProcedureRepository.Bigint(Actor(http)),
        ProcedureRepository.Integer(l), ProcedureRepository.Integer(o)));
}).WithTags("Games");

api.MapPost("/games/{gameId:long}/cards/weapon", async (long gameId, WeaponRequest body, HttpContext http, GameService games, CancellationToken ct) =>
    Results.Json(await games.PlayWeaponAsync(Positive(gameId), Actor(http), Positive(body.CardInstanceId), Positive(body.TargetPlayerId), ct))).WithTags("Cards");
api.MapPost("/games/{gameId:long}/cards/action", async (long gameId, ActionRequest body, HttpContext http, GameService games, CancellationToken ct) =>
{
    Positive(body.CardInstanceId);
    if (body.TargetPlayerId is not null) Positive(body.TargetPlayerId.Value);
    if (body.TargetCardInstanceId is not null) Positive(body.TargetCardInstanceId.Value);
    return Results.Json(await games.PlayActionAsync(Positive(gameId), Actor(http), body.CardInstanceId, body.TargetPlayerId, body.TargetZone?.ToWireValue(), body.TargetCardInstanceId, ct));
}).WithTags("Cards");
api.MapPost("/games/{gameId:long}/cards/property", async (long gameId, PropertyRequest body, HttpContext http, GameService games, CancellationToken ct) =>
    Results.Json(await games.PlayPropertyAsync(Positive(gameId), Actor(http), Positive(body.CardInstanceId), ct))).WithTags("Cards");
api.MapPost("/games/{gameId:long}/decisions/{decisionId:long}", async (long gameId, long decisionId, DecisionRequest body, HttpContext http, GameService games, CancellationToken ct) =>
{
    if (body.Choice == DecisionChoice.Accept && body.CardInstanceId is not null || body.Choice != DecisionChoice.Accept && body.CardInstanceId is null)
        throw new ArgumentException("cardInstanceId is required only for parry and discard_weapon.");
    if (body.CardInstanceId is not null) Positive(body.CardInstanceId.Value);
    return Results.Json(await games.ResolveDecisionAsync(Positive(gameId), Actor(http), Positive(decisionId), body.Choice.ToWireValue(), body.CardInstanceId, ct));
}).WithTags("Turns");
api.MapPost("/games/{gameId:long}/turn/end", async (long gameId, HttpContext http, GameService games, CancellationToken ct) =>
    Results.Json(await games.EndTurnAsync(Positive(gameId), Actor(http), ct))).WithTags("Turns");
api.MapPost("/games/{gameId:long}/turn/discard", async (long gameId, DiscardRequest body, HttpContext http, GameService games, CancellationToken ct) =>
{
    if (body.CardInstanceIds is null || body.CardInstanceIds.Any(id => id <= 0) || body.CardInstanceIds.Distinct().Count() != body.CardInstanceIds.Length)
        throw new ArgumentException("cardInstanceIds must be distinct positive IDs.");
    return Results.Json(await games.DiscardAsync(Positive(gameId), Actor(http), body.CardInstanceIds, ct));
}).WithTags("Turns");

app.Run();

static long Actor(HttpContext http) => long.TryParse(http.User.FindFirstValue("sub"), out var id) && id > 0
    ? id : throw new UnauthorizedAccessException("Invalid access token.");
static long Positive(long value) => value is > 0 and <= 9007199254740991 ? value : throw new ArgumentException("IDs must be positive.");
static (int limit, int offset) Pagination(int? limit, int? offset)
{
    var l = limit ?? 20; var o = offset ?? 0;
    if (l is < 1 or > 100 || o < 0) throw new ArgumentException("limit must be 1..100 and offset must be non-negative.");
    return (l, o);
}

internal sealed class StringEnumSchemaFilter : ISchemaFilter
{
    public void Apply(IOpenApiSchema schema, SchemaFilterContext context)
    {
        if (!context.Type.IsEnum || schema is not OpenApiSchema mutable) return;
        mutable.Type = JsonSchemaType.String;
        mutable.Format = null;
        mutable.Enum = Enum.GetNames(context.Type)
            .Select(name => (JsonNode)JsonValue.Create(JsonNamingPolicy.SnakeCaseLower.ConvertName(name))!)
            .ToList();
    }
}

