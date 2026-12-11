using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
namespace Storage.Migrations;
[DbContext(typeof(SamuraiSwordDbContext))]
[Migration("20261126140000_PublicGameFlow")]
public sealed class PublicGameFlow : Migration
{
 protected override void Up(MigrationBuilder migrationBuilder) => migrationBuilder.Sql(ProcedureSql.Read("0012_public_game_flow.sql"));
 protected override void Down(MigrationBuilder migrationBuilder) => throw new NotSupportedException("Restore a backup to roll back game procedure changes.");
}
