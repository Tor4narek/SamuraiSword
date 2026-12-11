using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Design;

namespace Storage;

public sealed class SamuraiSwordDbContextFactory : IDesignTimeDbContextFactory<SamuraiSwordDbContext>
{
    public SamuraiSwordDbContext CreateDbContext(string[] args)
    {
        var connectionString = Environment.GetEnvironmentVariable("SAMURAI_DB_CONNECTION")
            ?? "Host=localhost;Port=5547;Database=samurai_sword;Username=samurai;Password=samurai";

        var options = new DbContextOptionsBuilder<SamuraiSwordDbContext>()
            .UseNpgsql(connectionString)
            .UseSnakeCaseNamingConvention()
            .Options;

        return new SamuraiSwordDbContext(options);
    }
}

