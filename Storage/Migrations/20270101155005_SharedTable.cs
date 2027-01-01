using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Storage.Migrations
{
    /// <inheritdoc />
    public partial class SharedTable : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<bool>(
                name: "controller_ready",
                table: "player_sessions",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<string>(
                name: "mode",
                table: "game_sessions",
                type: "character varying(20)",
                maxLength: 20,
                nullable: false,
                defaultValue: "classic");

            migrationBuilder.AddCheckConstraint(
                name: "ck_game_sessions_mode",
                table: "game_sessions",
                sql: "mode IN ('classic', 'shared_table')");

            migrationBuilder.Sql(ProcedureSql.Read("0019_shared_table.sql"));
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            throw new NotSupportedException("Restore a backup to roll back the shared table procedures.");
        }
    }
}
