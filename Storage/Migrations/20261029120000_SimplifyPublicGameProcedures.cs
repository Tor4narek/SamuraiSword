using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

namespace Storage.Migrations;

[DbContext(typeof(SamuraiSwordDbContext))]
[Migration("20261029120000_SimplifyPublicGameProcedures")]
public sealed class SimplifyPublicGameProcedures : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder) =>
        migrationBuilder.Sql(ProcedureSql.Read("0010_simplify_public_game_procedures.sql"));

    protected override void Down(MigrationBuilder migrationBuilder) =>
        throw new NotSupportedException("Procedure contract rollback requires a database restore.");
}
