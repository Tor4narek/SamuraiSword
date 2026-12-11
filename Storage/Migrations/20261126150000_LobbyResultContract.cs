using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
namespace Storage.Migrations;
[DbContext(typeof(SamuraiSwordDbContext))]
[Migration("20261126150000_LobbyResultContract")]
public sealed class LobbyResultContract : Migration
{
 protected override void Up(MigrationBuilder migrationBuilder) => migrationBuilder.Sql(ProcedureSql.Read("0013_lobby_result_contract.sql"));
 protected override void Down(MigrationBuilder migrationBuilder) => throw new NotSupportedException("Restore a backup to roll back the response contract.");
}
