using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

namespace Storage.Migrations;

[DbContext(typeof(SamuraiSwordDbContext))]
[Migration("20261015100000_ApiContractFixes")]
public sealed class ApiContractFixes : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder) =>
        migrationBuilder.Sql(ProcedureSql.Read("0002_api_contract_fixes.sql"));

    protected override void Down(MigrationBuilder migrationBuilder)
    {
        // The initial procedure definitions are restored for rollback only.
        migrationBuilder.Sql(ProcedureSql.Read("0001_procedures.sql"));
    }
}
