using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
namespace Storage.Migrations;
[DbContext(typeof(SamuraiSwordDbContext))]
[Migration("20261126130000_FrontendState")]
public sealed class FrontendState : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder) => migrationBuilder.Sql(ProcedureSql.Read("0011_frontend_state.sql"));
    protected override void Down(MigrationBuilder migrationBuilder) => throw new NotSupportedException("Restore a database backup to roll back the public state contract.");
}
