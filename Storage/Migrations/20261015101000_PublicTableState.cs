using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

namespace Storage.Migrations;

[DbContext(typeof(SamuraiSwordDbContext))]
[Migration("20261015101000_PublicTableState")]
public sealed class PublicTableState : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder) =>
        migrationBuilder.Sql(ProcedureSql.Read("0003_public_table_state.sql"));

    protected override void Down(MigrationBuilder migrationBuilder) =>
        throw new NotSupportedException("Procedure contract rollback requires a database restore.");
}
