using System.Reflection;

namespace Storage.Migrations;

internal static class ProcedureSql
{
    public static string Read(string fileName)
    {
        var resourceName = $"Storage.Migrations.Sql.{fileName}";
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(resourceName)
            ?? throw new InvalidOperationException($"Embedded SQL resource '{resourceName}' was not found.");
        using var reader = new StreamReader(stream);
        return reader.ReadToEnd();
    }
}
