using System.Runtime.InteropServices;

var probe = args.Contains("--probe");
var key = probe ? Convert.ToHexString(System.Security.Cryptography.RandomNumberGenerator.GetBytes(32))
    : File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "remote.key")).Trim();
if (key.Length != 64) throw new InvalidDataException("Invalid remote key");
var builder = WebApplication.CreateSlimBuilder(args);
builder.WebHost.UseUrls(probe ? "http://127.0.0.1:0" : "http://127.0.0.1:28896");
var app = builder.Build();
using var state = new DisplayState();
const string apk = @"D:\AI\MonitorRemote\release\MonitorRemote.apk";
app.Use(async (context, next) =>
{
    if (context.Request.Headers.Authorization != "Bearer " + key)
    {
        context.Response.StatusCode = 401;
        return;
    }
    context.Response.Headers.CacheControl = "no-store";
    await next();
});
app.MapGet("/", () => Results.Text("Ready"));
app.MapGet("/status", () => state.Snapshot(ReleaseVersion()));
app.MapGet("/app.apk", () => File.Exists(apk)
    ? Results.File(apk, "application/vnd.android.package-archive") : Results.NotFound());
if (probe)
{
    await app.StartAsync();
    try
    {
        using var client = new HttpClient(new HttpClientHandler { UseProxy = false }) { BaseAddress = new Uri(app.Urls.Single()) };
        if ((int)(await client.GetAsync("/status")).StatusCode != 401) throw new Exception("Expected authentication");
        client.DefaultRequestHeaders.Authorization = new("Bearer", key);
        await Task.Delay(800);
        Console.WriteLine(await client.GetStringAsync("/status"));
    }
    finally { await app.StopAsync(); }
    return;
}
app.MapPost("/off", () => Display.SetPower(false));
app.MapPost("/on", () => Display.SetPower(true));
app.Run();

static int ReleaseVersion()
{
    try
    {
        return File.Exists(apk) && int.TryParse(File.ReadAllText(apk + ".version"), out var code) ? code : 0;
    }
    catch (IOException) { return 0; }
    catch (UnauthorizedAccessException) { return 0; }
}

static class Display
{
    [DllImport("user32.dll", SetLastError = true)]
    static extern nint SendMessageTimeoutW(nint hwnd, uint message, nuint wParam,
        nint lParam, uint flags, uint timeout, out nuint result);

    [DllImport("kernel32.dll")]
    static extern uint SetThreadExecutionState(uint flags);

    public static IResult SetPower(bool on)
    {
        // Wake once without keeping the screen awake after the request.
        if (on && SetThreadExecutionState(0x00000002) != 0)
            return Results.Ok();

        const uint WM_SYSCOMMAND = 0x0112, SC_MONITORPOWER = 0xF170;
        var sent = SendMessageTimeoutW(0xffff, WM_SYSCOMMAND, SC_MONITORPOWER,
            on ? -1 : 2, 2, 500, out _);
        return sent != 0 ? Results.Ok() : Results.StatusCode(503);
    }
}
