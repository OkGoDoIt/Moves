using Microsoft.EntityFrameworkCore;

public sealed class Boards(DbContextOptions<Boards> options) : DbContext(options)
{
    public DbSet<Board> BoardsList => Set<Board>();
    public DbSet<Score> Scores => Set<Score>();
    protected override void OnModelCreating(ModelBuilder model)
    {
        model.Entity<Board>().Property(b => b.Activity).HasConversion<string>();
        model.Entity<Board>().HasMany<Score>().WithOne().HasForeignKey(s => s.BoardId);
        model.Entity<Score>().HasKey(s => new { s.BoardId, s.Member });
        model.Entity<Score>().HasIndex(s => new { s.BoardId, s.Month, s.NameKey }).IsUnique();
    }
}

public enum Activity { Walking, Running, Cycling, Travel }

public sealed class Board
{
    public Guid Id { get; set; }
    public required string Owner { get; set; }
    public Guid Invite { get; set; } = Guid.NewGuid();
    public Activity Activity { get; set; }
    public DateTimeOffset Updated { get; set; }
}

public sealed class Score
{
    public Guid BoardId { get; set; }
    public required string Member { get; set; }
    public required string Name { get; set; }
    public required string NameKey { get; set; }
    public int Month { get; set; }
    public int TenthsKm { get; set; }
}

// Reads exclude old scores immediately. Also erase inactive data from storage.
public sealed class Expiry(IServiceScopeFactory scopes, TimeProvider clock, ILogger<Expiry> log) : BackgroundService
{
    public static int Month(DateTimeOffset now) => now.Year * 100 + now.Month;

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromHours(1));
        do
        {
            try
            {
                await using var scope = scopes.CreateAsyncScope();
                var db = scope.ServiceProvider.GetRequiredService<Boards>();
                var now = clock.GetUtcNow();
                var month = Month(now);
                await db.Scores.Where(s => s.Month != month).ExecuteDeleteAsync(stoppingToken);
                await db.BoardsList.Where(b => b.Updated < now.AddDays(-90)).ExecuteDeleteAsync(stoppingToken);
            }
            catch (Exception e) when (!stoppingToken.IsCancellationRequested)
            {
                log.LogError(e, "Could not expire old boards");
            }
        } while (await timer.WaitForNextTickAsync(stoppingToken));
    }
}
