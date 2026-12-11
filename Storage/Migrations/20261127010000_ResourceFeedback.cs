using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
namespace Storage.Migrations;
[DbContext(typeof(SamuraiSwordDbContext))]
[Migration("20261127010000_ResourceFeedback")]
public sealed class ResourceFeedback : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder) => migrationBuilder.Sql(ProcedureSql.Read("0015_resource_feedback.sql"));
    protected override void Down(MigrationBuilder migrationBuilder) => throw new NotSupportedException("Restore a backup to roll back resource feedback.");
}
