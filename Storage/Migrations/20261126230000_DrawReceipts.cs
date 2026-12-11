using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
namespace Storage.Migrations;
[DbContext(typeof(SamuraiSwordDbContext))]
[Migration("20261126230000_DrawReceipts")]
public sealed class DrawReceipts : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder) => migrationBuilder.Sql(ProcedureSql.Read("0014_draw_receipts.sql"));
    protected override void Down(MigrationBuilder migrationBuilder) => throw new NotSupportedException("Restore a backup to roll back draw receipts.");
}
