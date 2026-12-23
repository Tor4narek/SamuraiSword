using Microsoft.EntityFrameworkCore.Migrations;

namespace Storage.Migrations;

public partial class QaRoomVisibilityAndStateVersion : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.AddColumn<bool>(name: "is_private", table: "game_sessions", type: "boolean", nullable: false, defaultValue: false);
        migrationBuilder.AddColumn<long>(name: "state_version", table: "game_sessions", type: "bigint", nullable: false, defaultValue: 0L);
        migrationBuilder.AddColumn<DateTimeOffset>(name: "state_changed_at", table: "game_sessions",
            type: "timestamp with time zone", nullable: false, defaultValueSql: "CURRENT_TIMESTAMP");
        migrationBuilder.Sql(ProcedureSql.Read("0016_room_visibility_and_state_version.sql"));
    }

    protected override void Down(MigrationBuilder migrationBuilder) =>
        throw new NotSupportedException("Restore a backup to roll back room visibility and state versioning.");
}
