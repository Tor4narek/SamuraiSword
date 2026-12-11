using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

namespace Storage.Migrations;

[DbContext(typeof(SamuraiSwordDbContext))]
[Migration("20261015105000_JoinCodeAlphabet")]
public sealed class JoinCodeAlphabet : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder) =>
        migrationBuilder.Sql(ProcedureSql.Read("0007_join_code.sql"));

    protected override void Down(MigrationBuilder migrationBuilder) =>
        throw new NotSupportedException("Procedure contract rollback requires a database restore.");
}
