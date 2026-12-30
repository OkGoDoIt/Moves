using System.Security.Cryptography;
using System.Text.Json.Serialization;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.EntityFrameworkCore;
using Npgsql;

var builder = WebApplication.CreateBuilder(args);
builder.WebHost.ConfigureKestrel(o => o.Limits.MaxRequestBodySize = 2048);
builder.Services.AddDbContext<Boards>(options =>
    options.UseNpgsql(builder.Configuration.GetConnectionString("Moves")));
builder.Services.AddSingleton(TimeProvider.System);
builder.Services.AddHostedService<Expiry>();
builder.Services.ConfigureHttpJsonOptions(o =>
    o.SerializerOptions.UnmappedMemberHandling = JsonUnmappedMemberHandling.Disallow);
builder.Services.AddRateLimiter(o =>
{
    o.RejectionStatusCode = 429;
    o.AddPolicy("boards", context => RateLimitPartition.GetFixedWindowLimiter(
        context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = 90, Window = TimeSpan.FromMinutes(1) }));
});
var app = builder.Build();
using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<Boards>();
    await db.Database.MigrateAsync();
}
app.UseForwardedHeaders(new() { ForwardedHeaders = ForwardedHeaders.XForwardedFor });
app.Use(async (context, next) =>
{
    var headers = context.Response.Headers;
    headers.CacheControl = "no-store";
    headers["Referrer-Policy"] = "no-referrer";
    headers["X-Robots-Tag"] = "noindex, nofollow, noarchive";
    headers["X-Content-Type-Options"] = "nosniff";
    headers.ContentSecurityPolicy = "default-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'; object-src 'none'";
    await next();
});
app.UseDefaultFiles();
app.UseStaticFiles();
app.UseRateLimiter();
app.MapGet("/health", async (Boards db) =>
    await db.Database.CanConnectAsync() ? Results.Ok() : Results.StatusCode(503));

// The browser and phone both keep link capabilities in fragments. No nickname, board
// identifier, invite, or edit token belongs in request paths, analytics, or access logs.
app.MapPost("/api/boards/{action}", Handle).RequireRateLimiting("boards");
app.Run();

static async Task<IResult> Handle(string action, BoardRequest input, HttpRequest request,
    Boards db, TimeProvider clock, CancellationToken ct)
{
    if (input.Board == Guid.Empty) return Results.BadRequest();
    var auth = request.Headers.Authorization.ToString();
    string? member = auth.StartsWith("Bearer ", StringComparison.Ordinal) &&
        Guid.TryParseExact(auth[7..], "D", out var key) && key != Guid.Empty
        ? Convert.ToHexString(SHA256.HashData(key.ToByteArray())) : null;
    if (action != "view" && member is null) return Results.Unauthorized();
    var now = clock.GetUtcNow();
    var month = Expiry.Month(now);
    var board = await db.BoardsList.SingleOrDefaultAsync(b => b.Id == input.Board, ct);
    if (action == "create")
    {
        if (!Enum.TryParse<Activity>(input.Activity, out var activity) || activity.ToString() != input.Activity ||
            !Enum.IsDefined(activity)) return Results.BadRequest();
        if (board is null)
        {
            board = new Board { Id = input.Board, Owner = member!, Activity = activity, Updated = now };
            db.Add(board);
        }
        else if (board.Owner != member) return Results.Conflict();
    }
    if (board is null) return Results.NotFound();
    var owner = member == board.Owner;
    var canPost = owner || input.Invite == board.Invite;
    var scores = db.Scores.Where(s => s.BoardId == input.Board);
    switch (action)
    {
        case "create" or "view": break;
        case "close":
            if (!owner) return Results.StatusCode(403);
            db.Remove(board);
            break;
        case "remove":
            await scores.Where(s => s.Member == member).ExecuteDeleteAsync(ct);
            break;
        case "post":
            if (!canPost) return Results.StatusCode(403);
            if (input.Month != month || input.Activity != board.Activity.ToString()) return Results.Conflict();
            var name = input.Name?.Trim().Normalize();
            if (name is not { Length: >= 1 and <= 24 } || name.Any(char.IsControl) ||
                name.Any(c => char.GetUnicodeCategory(c) is System.Globalization.UnicodeCategory.Format) ||
                input.TenthsKm is not (>= 0 and <= 1_000_000)) return Results.BadRequest();
            var row = await scores.SingleOrDefaultAsync(s => s.Member == member, ct);
            if (row is null)
            {
                row = new Score { BoardId = board.Id, Member = member!, Name = name, NameKey = "" };
                db.Add(row);
            }
            row.Name = name;
            row.NameKey = name.ToUpperInvariant();
            row.TenthsKm = input.TenthsKm.Value;
            row.Month = month;
            board.Updated = now;
            break;
        default: return Results.NotFound();
    }
    try { await db.SaveChangesAsync(ct); }
    catch (DbUpdateConcurrencyException) { return Results.Conflict(); }
    catch (DbUpdateException e) when (e.InnerException is PostgresException { SqlState: PostgresErrorCodes.UniqueViolation })
    {
        return Results.Conflict();
    }
    if (action == "close") return Results.NoContent();
    var rows = await scores.Where(s => s.Month == month)
        .OrderByDescending(s => s.TenthsKm).ThenBy(s => s.NameKey)
        .Select(s => new { s.Name, s.TenthsKm, Mine = s.Member == member }).ToListAsync(ct);
    return Results.Ok(new { board.Id, Activity = board.Activity.ToString(), Month = month,
        Invite = owner ? board.Invite : (Guid?)null, CanPost = canPost, Rows = rows });
}

record BoardRequest(Guid Board, Guid? Invite = null, string? Activity = null,
    string? Name = null, int? Month = null, int? TenthsKm = null);
