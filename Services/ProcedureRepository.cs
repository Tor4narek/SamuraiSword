using System.Text.Json;
using Npgsql;
using NpgsqlTypes;

namespace Services;

/// <summary>Executes parameterized PostgreSQL procedures and returns their JSON result.</summary>
public sealed class ProcedureRepository(NpgsqlDataSource dataSource)
{
    public async Task<JsonElement?> CallAsync(string procedure, CancellationToken cancellationToken = default,
        params NpgsqlParameter[] parameters)
    {
        // Names come from server-side services; request values are always bound parameters.
        var placeholders = string.Join(", ", Enumerable.Range(1, parameters.Length).Select(i => $"${i}"));
        var sql = $"CALL {procedure}({(placeholders.Length == 0 ? "" : placeholders + ", ")}NULL)";
        await using var command = dataSource.CreateCommand(sql);
        foreach (var parameter in parameters) command.Parameters.Add(parameter);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken) || await reader.IsDBNullAsync(0, cancellationToken)) return null;
        using var json = JsonDocument.Parse(reader.GetString(0));
        return json.RootElement.Clone();
    }

    public static NpgsqlParameter Text(string? value) => Parameter(NpgsqlDbType.Text, value);
    public static NpgsqlParameter Boolean(bool value) => Parameter(NpgsqlDbType.Boolean, value);
    public static NpgsqlParameter Varchar(string value) => Parameter(NpgsqlDbType.Varchar, value);
    public static NpgsqlParameter Bigint(long? value) => Parameter(NpgsqlDbType.Bigint, value);
    public static NpgsqlParameter Integer(int value) => Parameter(NpgsqlDbType.Integer, value);
    public static NpgsqlParameter Smallint(short value) => Parameter(NpgsqlDbType.Smallint, value);
    public static NpgsqlParameter BigintArray(long[] value) => Parameter(NpgsqlDbType.Array | NpgsqlDbType.Bigint, value);

    private static NpgsqlParameter Parameter(NpgsqlDbType type, object? value) => new()
    {
        NpgsqlDbType = type,
        Value = value ?? DBNull.Value
    };
}

