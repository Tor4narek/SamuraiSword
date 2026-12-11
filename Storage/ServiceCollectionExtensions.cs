using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace Storage;

public static class ServiceCollectionExtensions
{
    public static IServiceCollection AddSamuraiSwordStorage(this IServiceCollection services, string connectionString) =>
        services.AddDbContext<SamuraiSwordDbContext>(options =>
            options.UseNpgsql(connectionString).UseSnakeCaseNamingConvention());
}
