using System;
using System.Text.Json;
using Microsoft.EntityFrameworkCore.Migrations;
using Npgsql.EntityFrameworkCore.PostgreSQL.Metadata;

#nullable disable

#pragma warning disable CA1814 // Prefer jagged arrays over multidimensional

namespace Storage.Migrations
{
    /// <inheritdoc />
    public partial class InitialCreate : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "cards",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    name = table.Column<string>(type: "character varying(80)", maxLength: 80, nullable: false),
                    description = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    type = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    effect_code = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    copy_count = table.Column<short>(type: "smallint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_cards", x => x.id);
                    table.CheckConstraint("ck_cards_copy_count", "copy_count > 0");
                });

            migrationBuilder.CreateTable(
                name: "characters",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    name = table.Column<string>(type: "character varying(50)", maxLength: 50, nullable: false),
                    base_resilience = table.Column<short>(type: "smallint", nullable: false),
                    ability_code = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    ability_description = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_characters", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "users",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    login = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    name = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    password_hash = table.Column<string>(type: "character varying(255)", maxLength: 255, nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false, defaultValueSql: "CURRENT_TIMESTAMP")
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_users", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "card_weapons",
                columns: table => new
                {
                    card_id = table.Column<long>(type: "bigint", nullable: false),
                    attack_difficulty = table.Column<short>(type: "smallint", nullable: false),
                    wounds = table.Column<short>(type: "smallint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_card_weapons", x => x.card_id);
                    table.CheckConstraint("ck_card_weapons_difficulty", "attack_difficulty > 0");
                    table.CheckConstraint("ck_card_weapons_wounds", "wounds > 0");
                    table.ForeignKey(
                        name: "fk_card_weapons_cards_card_id",
                        column: x => x.card_id,
                        principalTable: "cards",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "game_sessions",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    host_user_id = table.Column<long>(type: "bigint", nullable: false),
                    join_code = table.Column<string>(type: "character(6)", fixedLength: true, maxLength: 6, nullable: false),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    player_count = table.Column<short>(type: "smallint", nullable: false),
                    max_players = table.Column<short>(type: "smallint", nullable: false, defaultValue: (short)7),
                    turn_duration_seconds = table.Column<int>(type: "integer", nullable: false, defaultValue: 60),
                    reaction_duration_seconds = table.Column<int>(type: "integer", nullable: false, defaultValue: 15),
                    ruleset_code = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false, defaultValue: "base"),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false, defaultValueSql: "CURRENT_TIMESTAMP"),
                    started_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    finished_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_game_sessions", x => x.id);
                    table.CheckConstraint("ck_game_sessions_capacity", "max_players BETWEEN 4 AND 7");
                    table.CheckConstraint("ck_game_sessions_durations", "turn_duration_seconds > 0 AND reaction_duration_seconds > 0");
                    table.CheckConstraint("ck_game_sessions_player_count", "player_count BETWEEN 0 AND max_players");
                    table.ForeignKey(
                        name: "fk_game_sessions_users_host_user_id",
                        column: x => x.host_user_id,
                        principalTable: "users",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "game_results",
                columns: table => new
                {
                    game_id = table.Column<long>(type: "bigint", nullable: false),
                    reason = table.Column<string>(type: "character varying(50)", maxLength: 50, nullable: false),
                    winner_team = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: true),
                    scores_json = table.Column<JsonDocument>(type: "jsonb", nullable: false),
                    finished_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_game_results", x => x.game_id);
                    table.ForeignKey(
                        name: "fk_game_results_game_sessions_game_id",
                        column: x => x.game_id,
                        principalTable: "game_sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "player_sessions",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    game_id = table.Column<long>(type: "bigint", nullable: false),
                    user_id = table.Column<long>(type: "bigint", nullable: false),
                    character_id = table.Column<long>(type: "bigint", nullable: true),
                    role = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: true),
                    role_variant = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: true),
                    seat_position = table.Column<short>(type: "smallint", nullable: false),
                    honor_tokens = table.Column<short>(type: "smallint", nullable: false, defaultValue: (short)4),
                    resilience_current = table.Column<short>(type: "smallint", nullable: false),
                    is_revealed = table.Column<bool>(type: "boolean", nullable: false),
                    is_reacted = table.Column<bool>(type: "boolean", nullable: false),
                    is_active = table.Column<bool>(type: "boolean", nullable: false, defaultValue: true),
                    joined_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false, defaultValueSql: "CURRENT_TIMESTAMP")
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_player_sessions", x => x.id);
                    table.CheckConstraint("ck_player_sessions_seat", "seat_position BETWEEN 1 AND 7");
                    table.CheckConstraint("ck_player_sessions_tokens", "honor_tokens >= 0 AND resilience_current >= 0");
                    table.ForeignKey(
                        name: "fk_player_sessions_characters_character_id",
                        column: x => x.character_id,
                        principalTable: "characters",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "fk_player_sessions_game_sessions_game_id",
                        column: x => x.game_id,
                        principalTable: "game_sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_player_sessions_users_user_id",
                        column: x => x.user_id,
                        principalTable: "users",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "request_results",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    user_id = table.Column<long>(type: "bigint", nullable: false),
                    idempotency_key = table.Column<Guid>(type: "uuid", nullable: false),
                    game_id = table.Column<long>(type: "bigint", nullable: true),
                    operation_code = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: false),
                    input_hash = table.Column<string>(type: "character varying(128)", maxLength: 128, nullable: false),
                    result_json = table.Column<JsonDocument>(type: "jsonb", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false, defaultValueSql: "CURRENT_TIMESTAMP")
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_request_results", x => x.id);
                    table.ForeignKey(
                        name: "fk_request_results_game_sessions_game_id",
                        column: x => x.game_id,
                        principalTable: "game_sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_request_results_users_user_id",
                        column: x => x.user_id,
                        principalTable: "users",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "card_instances",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    game_id = table.Column<long>(type: "bigint", nullable: false),
                    card_id = table.Column<long>(type: "bigint", nullable: false),
                    holder_player_id = table.Column<long>(type: "bigint", nullable: true),
                    location = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    position = table.Column<int>(type: "integer", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_card_instances", x => x.id);
                    table.CheckConstraint("ck_card_instances_position", "position IS NULL OR position >= 0");
                    table.ForeignKey(
                        name: "fk_card_instances_cards_card_id",
                        column: x => x.card_id,
                        principalTable: "cards",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "fk_card_instances_game_sessions_game_id",
                        column: x => x.game_id,
                        principalTable: "game_sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_card_instances_player_sessions_holder_player_id",
                        column: x => x.holder_player_id,
                        principalTable: "player_sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.SetNull);
                });

            migrationBuilder.CreateTable(
                name: "turns",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    game_id = table.Column<long>(type: "bigint", nullable: false),
                    player_id = table.Column<long>(type: "bigint", nullable: false),
                    turn_number = table.Column<int>(type: "integer", nullable: false),
                    phase = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    deadline_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false, defaultValueSql: "CURRENT_TIMESTAMP"),
                    ended_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    weapons_played = table.Column<short>(type: "smallint", nullable: false),
                    end_requested = table.Column<bool>(type: "boolean", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_turns", x => x.id);
                    table.CheckConstraint("ck_turns_number", "turn_number > 0 AND weapons_played >= 0");
                    table.ForeignKey(
                        name: "fk_turns_game_sessions_game_id",
                        column: x => x.game_id,
                        principalTable: "game_sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_turns_player_sessions_player_id",
                        column: x => x.player_id,
                        principalTable: "player_sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "pending_effects",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    game_id = table.Column<long>(type: "bigint", nullable: false),
                    source_player_id = table.Column<long>(type: "bigint", nullable: false),
                    card_instance_id = table.Column<long>(type: "bigint", nullable: true),
                    effect_code = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    payload = table.Column<JsonDocument>(type: "jsonb", nullable: false),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false, defaultValueSql: "CURRENT_TIMESTAMP"),
                    resolved_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_pending_effects", x => x.id);
                    table.ForeignKey(
                        name: "fk_pending_effects_card_instances_card_instance_id",
                        column: x => x.card_instance_id,
                        principalTable: "card_instances",
                        principalColumn: "id",
                        onDelete: ReferentialAction.SetNull);
                    table.ForeignKey(
                        name: "fk_pending_effects_game_sessions_game_id",
                        column: x => x.game_id,
                        principalTable: "game_sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_pending_effects_player_sessions_source_player_id",
                        column: x => x.source_player_id,
                        principalTable: "player_sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "game_actions",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    game_id = table.Column<long>(type: "bigint", nullable: false),
                    turn_id = table.Column<long>(type: "bigint", nullable: true),
                    player_id = table.Column<long>(type: "bigint", nullable: true),
                    type = table.Column<string>(type: "character varying(50)", maxLength: 50, nullable: false),
                    payload = table.Column<JsonDocument>(type: "jsonb", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false, defaultValueSql: "CURRENT_TIMESTAMP")
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_game_actions", x => x.id);
                    table.ForeignKey(
                        name: "fk_game_actions_game_sessions_game_id",
                        column: x => x.game_id,
                        principalTable: "game_sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_game_actions_player_sessions_player_id",
                        column: x => x.player_id,
                        principalTable: "player_sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.SetNull);
                    table.ForeignKey(
                        name: "fk_game_actions_turns_turn_id",
                        column: x => x.turn_id,
                        principalTable: "turns",
                        principalColumn: "id",
                        onDelete: ReferentialAction.SetNull);
                });

            migrationBuilder.CreateTable(
                name: "pending_decisions",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    game_id = table.Column<long>(type: "bigint", nullable: false),
                    effect_id = table.Column<long>(type: "bigint", nullable: false),
                    player_id = table.Column<long>(type: "bigint", nullable: false),
                    kind = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    allowed_choices = table.Column<JsonDocument>(type: "jsonb", nullable: false),
                    default_choice = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    deadline_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    resolved_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    payload = table.Column<JsonDocument>(type: "jsonb", nullable: false),
                    queue_position = table.Column<int>(type: "integer", nullable: false),
                    choice = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: true),
                    chosen_card_instance_id = table.Column<long>(type: "bigint", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_pending_decisions", x => x.id);
                    table.CheckConstraint("ck_pending_decisions_queue", "queue_position >= 0");
                    table.ForeignKey(
                        name: "fk_pending_decisions_card_instances_chosen_card_instance_id",
                        column: x => x.chosen_card_instance_id,
                        principalTable: "card_instances",
                        principalColumn: "id",
                        onDelete: ReferentialAction.SetNull);
                    table.ForeignKey(
                        name: "fk_pending_decisions_pending_effects_effect_id",
                        column: x => x.effect_id,
                        principalTable: "pending_effects",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_pending_decisions_player_sessions_player_id",
                        column: x => x.player_id,
                        principalTable: "player_sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.InsertData(
                table: "cards",
                columns: new[] { "id", "copy_count", "description", "effect_code", "name", "type" },
                values: new object[,]
                {
                    { 1L, (short)8, null, "shuriken", "Shuriken", "Weapon" },
                    { 2L, (short)8, null, "wakizashi", "Wakizashi", "Weapon" },
                    { 3L, (short)8, null, "bo", "Bo", "Weapon" },
                    { 4L, (short)4, null, "nodachi", "Nodachi", "Weapon" },
                    { 5L, (short)4, null, "daikyu", "Daikyu", "Weapon" },
                    { 6L, (short)4, null, "naginata", "Naginata", "Weapon" },
                    { 7L, (short)15, null, "parry", "Defense", "Action" },
                    { 8L, (short)3, null, "battle_cry", "Battle Cry", "Action" },
                    { 9L, (short)3, null, "jujutsu", "Jujutsu", "Action" },
                    { 10L, (short)3, null, "rest", "Rest", "Action" },
                    { 11L, (short)3, null, "trick", "Trick", "Action" },
                    { 12L, (short)3, null, "geisha", "Geisha", "Action" },
                    { 13L, (short)2, null, "tea_ceremony", "Tea Ceremony", "Action" },
                    { 14L, (short)3, null, "fast_draw", "Quickness", "Property" },
                    { 15L, (short)3, null, "focus", "Cold Blood", "Property" },
                    { 16L, (short)3, null, "armor", "Armor", "Property" }
                });

            migrationBuilder.InsertData(
                table: "characters",
                columns: new[] { "id", "ability_code", "ability_description", "base_resilience", "name" },
                values: new object[,]
                {
                    { 1L, "musashi", "Weapons deal one additional wound.", (short)5, "Musashi" },
                    { 2L, "kojiro", "Ignores weapon difficulty modifiers.", (short)5, "Kojiro" },
                    { 3L, "tomoe", "Draws a card after a successful weapon hit.", (short)5, "Tomoe" },
                    { 4L, "hideyoshi", "Draws one extra card during the draw phase.", (short)4, "Hideyoshi" },
                    { 5L, "benkei", "Attack difficulty against this character is increased.", (short)5, "Benkei" },
                    { 6L, "gintiyo", "Receives at most one wound from each weapon.", (short)4, "Gintiyo" }
                });

            migrationBuilder.InsertData(
                table: "card_weapons",
                columns: new[] { "card_id", "attack_difficulty", "wounds" },
                values: new object[,]
                {
                    { 1L, (short)1, (short)1 },
                    { 2L, (short)2, (short)1 },
                    { 3L, (short)2, (short)2 },
                    { 4L, (short)3, (short)3 },
                    { 5L, (short)3, (short)2 },
                    { 6L, (short)4, (short)2 }
                });

            migrationBuilder.CreateIndex(
                name: "ix_card_instances_card_id",
                table: "card_instances",
                column: "card_id");

            migrationBuilder.CreateIndex(
                name: "ix_card_instances_game_id_location_position",
                table: "card_instances",
                columns: new[] { "game_id", "location", "position" });

            migrationBuilder.CreateIndex(
                name: "ix_card_instances_holder_player_id",
                table: "card_instances",
                column: "holder_player_id");

            migrationBuilder.CreateIndex(
                name: "ix_cards_effect_code",
                table: "cards",
                column: "effect_code",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_characters_ability_code",
                table: "characters",
                column: "ability_code",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_characters_name",
                table: "characters",
                column: "name",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_game_actions_game_id_id",
                table: "game_actions",
                columns: new[] { "game_id", "id" });

            migrationBuilder.CreateIndex(
                name: "ix_game_actions_player_id",
                table: "game_actions",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_game_actions_turn_id",
                table: "game_actions",
                column: "turn_id");

            migrationBuilder.CreateIndex(
                name: "ix_game_sessions_host_user_id",
                table: "game_sessions",
                column: "host_user_id");

            migrationBuilder.CreateIndex(
                name: "ix_game_sessions_join_code",
                table: "game_sessions",
                column: "join_code",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_game_sessions_status",
                table: "game_sessions",
                column: "status");

            migrationBuilder.CreateIndex(
                name: "ix_pending_decisions_chosen_card_instance_id",
                table: "pending_decisions",
                column: "chosen_card_instance_id");

            migrationBuilder.CreateIndex(
                name: "ix_pending_decisions_effect_id_queue_position",
                table: "pending_decisions",
                columns: new[] { "effect_id", "queue_position" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_pending_decisions_game_id_status_deadline_at",
                table: "pending_decisions",
                columns: new[] { "game_id", "status", "deadline_at" });

            migrationBuilder.CreateIndex(
                name: "ix_pending_decisions_player_id",
                table: "pending_decisions",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_pending_effects_card_instance_id",
                table: "pending_effects",
                column: "card_instance_id");

            migrationBuilder.CreateIndex(
                name: "ix_pending_effects_game_id_status",
                table: "pending_effects",
                columns: new[] { "game_id", "status" });

            migrationBuilder.CreateIndex(
                name: "ix_pending_effects_source_player_id",
                table: "pending_effects",
                column: "source_player_id");

            migrationBuilder.CreateIndex(
                name: "ix_player_sessions_character_id",
                table: "player_sessions",
                column: "character_id");

            migrationBuilder.CreateIndex(
                name: "ix_player_sessions_game_id_seat_position",
                table: "player_sessions",
                columns: new[] { "game_id", "seat_position" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_player_sessions_game_id_user_id",
                table: "player_sessions",
                columns: new[] { "game_id", "user_id" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_player_sessions_user_id",
                table: "player_sessions",
                column: "user_id");

            migrationBuilder.CreateIndex(
                name: "ix_request_results_game_id",
                table: "request_results",
                column: "game_id");

            migrationBuilder.CreateIndex(
                name: "ix_request_results_user_id_idempotency_key",
                table: "request_results",
                columns: new[] { "user_id", "idempotency_key" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_turns_game_id_ended_at",
                table: "turns",
                columns: new[] { "game_id", "ended_at" });

            migrationBuilder.CreateIndex(
                name: "ix_turns_game_id_turn_number",
                table: "turns",
                columns: new[] { "game_id", "turn_number" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_turns_player_id",
                table: "turns",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_users_login",
                table: "users",
                column: "login",
                unique: true);

            migrationBuilder.Sql(ProcedureSql.Read("0001_procedures.sql"));
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql("DROP SCHEMA IF EXISTS auth_api CASCADE; DROP SCHEMA IF EXISTS game_api CASCADE; DROP SCHEMA IF EXISTS game_internal CASCADE;");

            migrationBuilder.DropTable(
                name: "card_weapons");

            migrationBuilder.DropTable(
                name: "game_actions");

            migrationBuilder.DropTable(
                name: "game_results");

            migrationBuilder.DropTable(
                name: "pending_decisions");

            migrationBuilder.DropTable(
                name: "request_results");

            migrationBuilder.DropTable(
                name: "turns");

            migrationBuilder.DropTable(
                name: "pending_effects");

            migrationBuilder.DropTable(
                name: "card_instances");

            migrationBuilder.DropTable(
                name: "cards");

            migrationBuilder.DropTable(
                name: "player_sessions");

            migrationBuilder.DropTable(
                name: "characters");

            migrationBuilder.DropTable(
                name: "game_sessions");

            migrationBuilder.DropTable(
                name: "users");
        }
    }
}
