using Microsoft.EntityFrameworkCore;
using Storage.Entities;
using Storage.Enums;

namespace Storage;

public sealed class SamuraiSwordDbContext(DbContextOptions<SamuraiSwordDbContext> options) : DbContext(options)
{
    public DbSet<User> Users => Set<User>();
    public DbSet<GameSession> GameSessions => Set<GameSession>();
    public DbSet<PlayerSession> PlayerSessions => Set<PlayerSession>();
    public DbSet<Turn> Turns => Set<Turn>();
    public DbSet<Character> Characters => Set<Character>();
    public DbSet<Card> Cards => Set<Card>();
    public DbSet<CardWeapon> CardWeapons => Set<CardWeapon>();
    public DbSet<CardInstance> CardInstances => Set<CardInstance>();
    public DbSet<PendingEffect> PendingEffects => Set<PendingEffect>();
    public DbSet<PendingDecision> PendingDecisions => Set<PendingDecision>();
    public DbSet<GameAction> GameActions => Set<GameAction>();
    public DbSet<RequestResult> RequestResults => Set<RequestResult>();
    public DbSet<GameResult> GameResults => Set<GameResult>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        modelBuilder.Entity<User>(entity =>
        {
            entity.ToTable("users");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Login).HasMaxLength(30).IsRequired();
            entity.Property(x => x.Name).HasMaxLength(30).IsRequired();
            entity.Property(x => x.PasswordHash).HasMaxLength(255).IsRequired();
            entity.Property(x => x.CreatedAt).HasDefaultValueSql("CURRENT_TIMESTAMP");
            entity.HasIndex(x => x.Login).IsUnique();
        });

        modelBuilder.Entity<GameSession>(entity =>
        {
            entity.ToTable("game_sessions", t =>
            {
                t.HasCheckConstraint("ck_game_sessions_capacity", "max_players BETWEEN 4 AND 7");
                t.HasCheckConstraint("ck_game_sessions_player_count", "player_count BETWEEN 0 AND max_players");
                t.HasCheckConstraint("ck_game_sessions_durations", "turn_duration_seconds > 0 AND reaction_duration_seconds > 0");
                t.HasCheckConstraint("ck_game_sessions_mode", "mode IN ('classic', 'shared_table')");
            });
            entity.HasKey(x => x.Id);
            entity.Property(x => x.JoinCode).HasMaxLength(6).IsFixedLength();
            entity.Property(x => x.IsPrivate).HasDefaultValue(false);
            entity.Property(x => x.Mode).HasMaxLength(20).HasDefaultValue("classic");
            entity.Property(x => x.StateVersion).HasDefaultValue(0L);
            entity.Property(x => x.StateChangedAt).HasDefaultValueSql("CURRENT_TIMESTAMP");
            entity.Property(x => x.Status).HasConversion<string>().HasMaxLength(20);
            entity.Property(x => x.RulesetCode).HasMaxLength(30);
            entity.Property(x => x.MaxPlayers).HasDefaultValue((short)7);
            entity.Property(x => x.TurnDurationSeconds).HasDefaultValue(60);
            entity.Property(x => x.ReactionDurationSeconds).HasDefaultValue(15);
            entity.Property(x => x.RulesetCode).HasDefaultValue("base");
            entity.Property(x => x.CreatedAt).HasDefaultValueSql("CURRENT_TIMESTAMP");
            entity.HasIndex(x => x.JoinCode).IsUnique();
            entity.HasIndex(x => x.Status);
            entity.HasOne(x => x.HostUser).WithMany(x => x.HostedGames).HasForeignKey(x => x.HostUserId).OnDelete(DeleteBehavior.Restrict);
        });

        modelBuilder.Entity<Character>(entity =>
        {
            entity.ToTable("characters");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Name).HasMaxLength(50);
            entity.Property(x => x.AbilityCode).HasMaxLength(40);
            entity.Property(x => x.AbilityDescription).HasMaxLength(500);
            entity.HasIndex(x => x.Name).IsUnique();
            entity.HasIndex(x => x.AbilityCode).IsUnique();
            entity.HasData(
                new Character { Id = 1, Name = "Musashi", BaseResilience = 5, AbilityCode = "musashi", AbilityDescription = "Weapons deal one additional wound." },
                new Character { Id = 2, Name = "Kojiro", BaseResilience = 5, AbilityCode = "kojiro", AbilityDescription = "Ignores weapon difficulty modifiers." },
                new Character { Id = 3, Name = "Tomoe", BaseResilience = 5, AbilityCode = "tomoe", AbilityDescription = "Draws a card after a successful weapon hit." },
                new Character { Id = 4, Name = "Hideyoshi", BaseResilience = 4, AbilityCode = "hideyoshi", AbilityDescription = "Draws one extra card during the draw phase." },
                new Character { Id = 5, Name = "Benkei", BaseResilience = 5, AbilityCode = "benkei", AbilityDescription = "Attack difficulty against this character is increased." },
                new Character { Id = 6, Name = "Gintiyo", BaseResilience = 4, AbilityCode = "gintiyo", AbilityDescription = "Receives at most one wound from each weapon." });
        });

        modelBuilder.Entity<PlayerSession>(entity =>
        {
            entity.ToTable("player_sessions", t =>
            {
                t.HasCheckConstraint("ck_player_sessions_seat", "seat_position BETWEEN 1 AND 7");
                t.HasCheckConstraint("ck_player_sessions_tokens", "honor_tokens >= 0 AND resilience_current >= 0");
            });
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Role).HasConversion<string>().HasMaxLength(20);
            entity.Property(x => x.RoleVariant).HasMaxLength(30);
            entity.Property(x => x.HonorTokens).HasDefaultValue((short)4);
            entity.Property(x => x.IsActive).HasDefaultValue(true);
            entity.Property(x => x.ControllerReady).HasDefaultValue(false);
            entity.Property(x => x.JoinedAt).HasDefaultValueSql("CURRENT_TIMESTAMP");
            entity.HasIndex(x => new { x.GameId, x.UserId }).IsUnique();
            entity.HasIndex(x => new { x.GameId, x.SeatPosition }).IsUnique();
            entity.HasOne(x => x.Game).WithMany(x => x.Players).HasForeignKey(x => x.GameId).OnDelete(DeleteBehavior.Cascade);
            entity.HasOne(x => x.User).WithMany(x => x.PlayerSessions).HasForeignKey(x => x.UserId).OnDelete(DeleteBehavior.Restrict);
            entity.HasOne(x => x.Character).WithMany(x => x.PlayerSessions).HasForeignKey(x => x.CharacterId).OnDelete(DeleteBehavior.Restrict);
        });

        modelBuilder.Entity<Turn>(entity =>
        {
            entity.ToTable("turns", t => t.HasCheckConstraint("ck_turns_number", "turn_number > 0 AND weapons_played >= 0"));
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Phase).HasConversion<string>().HasMaxLength(30);
            entity.Property(x => x.CreatedAt).HasDefaultValueSql("CURRENT_TIMESTAMP");
            entity.HasIndex(x => new { x.GameId, x.TurnNumber }).IsUnique();
            entity.HasIndex(x => new { x.GameId, x.EndedAt });
            entity.HasOne(x => x.Game).WithMany(x => x.Turns).HasForeignKey(x => x.GameId).OnDelete(DeleteBehavior.Cascade);
            entity.HasOne(x => x.Player).WithMany().HasForeignKey(x => x.PlayerId).OnDelete(DeleteBehavior.Restrict);
        });

        modelBuilder.Entity<Card>(entity =>
        {
            entity.ToTable("cards", t => t.HasCheckConstraint("ck_cards_copy_count", "copy_count > 0"));
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Name).HasMaxLength(80);
            entity.Property(x => x.Description).HasMaxLength(500);
            entity.Property(x => x.Type).HasConversion<string>().HasMaxLength(20);
            entity.Property(x => x.EffectCode).HasMaxLength(40);
            entity.HasIndex(x => x.EffectCode).IsUnique();
            entity.HasData(SeedCards());
        });

        modelBuilder.Entity<CardWeapon>(entity =>
        {
            entity.ToTable("card_weapons", t =>
            {
                t.HasCheckConstraint("ck_card_weapons_difficulty", "attack_difficulty > 0");
                t.HasCheckConstraint("ck_card_weapons_wounds", "wounds > 0");
            });
            entity.HasKey(x => x.CardId);
            entity.HasOne(x => x.Card).WithOne(x => x.Weapon).HasForeignKey<CardWeapon>(x => x.CardId).OnDelete(DeleteBehavior.Cascade);
            entity.HasData(
                new CardWeapon { CardId = 1, AttackDifficulty = 1, Wounds = 1 },
                new CardWeapon { CardId = 2, AttackDifficulty = 2, Wounds = 1 },
                new CardWeapon { CardId = 3, AttackDifficulty = 2, Wounds = 2 },
                new CardWeapon { CardId = 4, AttackDifficulty = 3, Wounds = 3 },
                new CardWeapon { CardId = 5, AttackDifficulty = 3, Wounds = 2 },
                new CardWeapon { CardId = 6, AttackDifficulty = 4, Wounds = 2 });
        });

        modelBuilder.Entity<CardInstance>(entity =>
        {
            entity.ToTable("card_instances", t => t.HasCheckConstraint("ck_card_instances_position", "position IS NULL OR position >= 0"));
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Location).HasConversion<string>().HasMaxLength(20);
            entity.HasIndex(x => new { x.GameId, x.Location, x.Position });
            entity.HasOne(x => x.Game).WithMany(x => x.CardInstances).HasForeignKey(x => x.GameId).OnDelete(DeleteBehavior.Cascade);
            entity.HasOne(x => x.Card).WithMany(x => x.Instances).HasForeignKey(x => x.CardId).OnDelete(DeleteBehavior.Restrict);
            entity.HasOne(x => x.HolderPlayer).WithMany(x => x.Cards).HasForeignKey(x => x.HolderPlayerId).OnDelete(DeleteBehavior.SetNull);
        });

        modelBuilder.Entity<PendingEffect>(entity =>
        {
            entity.ToTable("pending_effects");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.EffectCode).HasMaxLength(40);
            entity.Property(x => x.Payload).HasColumnType("jsonb");
            entity.Property(x => x.Status).HasConversion<string>().HasMaxLength(20);
            entity.Property(x => x.CreatedAt).HasDefaultValueSql("CURRENT_TIMESTAMP");
            entity.HasIndex(x => new { x.GameId, x.Status });
            entity.HasOne<GameSession>().WithMany().HasForeignKey(x => x.GameId).OnDelete(DeleteBehavior.Cascade);
            entity.HasOne<PlayerSession>().WithMany().HasForeignKey(x => x.SourcePlayerId).OnDelete(DeleteBehavior.Restrict);
            entity.HasOne<CardInstance>().WithMany().HasForeignKey(x => x.CardInstanceId).OnDelete(DeleteBehavior.SetNull);
        });

        modelBuilder.Entity<PendingDecision>(entity =>
        {
            entity.ToTable("pending_decisions", t => t.HasCheckConstraint("ck_pending_decisions_queue", "queue_position >= 0"));
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Kind).HasMaxLength(40);
            entity.Property(x => x.AllowedChoices).HasColumnType("jsonb");
            entity.Property(x => x.DefaultChoice).HasMaxLength(40);
            entity.Property(x => x.Status).HasConversion<string>().HasMaxLength(20);
            entity.Property(x => x.Payload).HasColumnType("jsonb");
            entity.Property(x => x.Choice).HasMaxLength(40);
            entity.HasIndex(x => new { x.GameId, x.Status, x.DeadlineAt });
            entity.HasIndex(x => new { x.EffectId, x.QueuePosition }).IsUnique();
            entity.HasOne<PendingEffect>().WithMany().HasForeignKey(x => x.EffectId).OnDelete(DeleteBehavior.Cascade);
            entity.HasOne<PlayerSession>().WithMany().HasForeignKey(x => x.PlayerId).OnDelete(DeleteBehavior.Restrict);
            entity.HasOne<CardInstance>().WithMany().HasForeignKey(x => x.ChosenCardInstanceId).OnDelete(DeleteBehavior.SetNull);
        });

        modelBuilder.Entity<GameAction>(entity =>
        {
            entity.ToTable("game_actions");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Type).HasMaxLength(50);
            entity.Property(x => x.Payload).HasColumnType("jsonb");
            entity.Property(x => x.CreatedAt).HasDefaultValueSql("CURRENT_TIMESTAMP");
            entity.HasIndex(x => new { x.GameId, x.Id });
            entity.HasOne<GameSession>().WithMany().HasForeignKey(x => x.GameId).OnDelete(DeleteBehavior.Cascade);
            entity.HasOne<Turn>().WithMany().HasForeignKey(x => x.TurnId).OnDelete(DeleteBehavior.SetNull);
            entity.HasOne<PlayerSession>().WithMany().HasForeignKey(x => x.PlayerId).OnDelete(DeleteBehavior.SetNull);
        });

        modelBuilder.Entity<RequestResult>(entity =>
        {
            entity.ToTable("request_results");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.OperationCode).HasMaxLength(60);
            entity.Property(x => x.InputHash).HasMaxLength(128);
            entity.Property(x => x.ResultJson).HasColumnType("jsonb");
            entity.Property(x => x.CreatedAt).HasDefaultValueSql("CURRENT_TIMESTAMP");
            entity.HasIndex(x => new { x.UserId, x.IdempotencyKey }).IsUnique();
            entity.HasOne<User>().WithMany().HasForeignKey(x => x.UserId).OnDelete(DeleteBehavior.Cascade);
            entity.HasOne<GameSession>().WithMany().HasForeignKey(x => x.GameId).OnDelete(DeleteBehavior.Cascade);
        });

        modelBuilder.Entity<GameResult>(entity =>
        {
            entity.ToTable("game_results");
            entity.HasKey(x => x.GameId);
            entity.Property(x => x.Reason).HasMaxLength(50);
            entity.Property(x => x.WinnerTeam).HasMaxLength(30);
            entity.Property(x => x.ScoresJson).HasColumnType("jsonb");
            entity.HasOne<GameSession>().WithOne().HasForeignKey<GameResult>(x => x.GameId).OnDelete(DeleteBehavior.Cascade);
        });
    }

    private static Card[] SeedCards() =>
    [
        new() { Id = 1, Name = "Shuriken", Type = CardType.Weapon, EffectCode = "shuriken", CopyCount = 8 },
        new() { Id = 2, Name = "Wakizashi", Type = CardType.Weapon, EffectCode = "wakizashi", CopyCount = 8 },
        new() { Id = 3, Name = "Bo", Type = CardType.Weapon, EffectCode = "bo", CopyCount = 8 },
        new() { Id = 4, Name = "Nodachi", Type = CardType.Weapon, EffectCode = "nodachi", CopyCount = 4 },
        new() { Id = 5, Name = "Daikyu", Type = CardType.Weapon, EffectCode = "daikyu", CopyCount = 4 },
        new() { Id = 6, Name = "Naginata", Type = CardType.Weapon, EffectCode = "naginata", CopyCount = 4 },
        new() { Id = 7, Name = "Defense", Type = CardType.Action, EffectCode = "parry", CopyCount = 15 },
        new() { Id = 8, Name = "Battle Cry", Type = CardType.Action, EffectCode = "battle_cry", CopyCount = 3 },
        new() { Id = 9, Name = "Jujutsu", Type = CardType.Action, EffectCode = "jujutsu", CopyCount = 3 },
        new() { Id = 10, Name = "Rest", Type = CardType.Action, EffectCode = "rest", CopyCount = 3 },
        new() { Id = 11, Name = "Trick", Type = CardType.Action, EffectCode = "trick", CopyCount = 3 },
        new() { Id = 12, Name = "Geisha", Type = CardType.Action, EffectCode = "geisha", CopyCount = 3 },
        new() { Id = 13, Name = "Tea Ceremony", Type = CardType.Action, EffectCode = "tea_ceremony", CopyCount = 2 },
        new() { Id = 14, Name = "Quickness", Type = CardType.Property, EffectCode = "fast_draw", CopyCount = 3 },
        new() { Id = 15, Name = "Cold Blood", Type = CardType.Property, EffectCode = "focus", CopyCount = 3 },
        new() { Id = 16, Name = "Armor", Type = CardType.Property, EffectCode = "armor", CopyCount = 3 }
    ];
}

