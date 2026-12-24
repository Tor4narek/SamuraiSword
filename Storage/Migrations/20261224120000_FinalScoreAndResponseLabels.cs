using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

namespace Storage.Migrations;

[DbContext(typeof(SamuraiSwordDbContext))]
[Migration("20261224120000_FinalScoreAndResponseLabels")]
public partial class FinalScoreAndResponseLabels : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder) =>
        migrationBuilder.Sql(ProcedureSql.Read("0017_final_score_and_response_labels.sql"));

    protected override void Down(MigrationBuilder migrationBuilder) =>
        throw new NotSupportedException("Restore a backup to roll back the scoring procedures.");
}
