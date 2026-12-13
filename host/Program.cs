using System.Runtime.InteropServices;

var key = File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "remote.key")).Trim();
if (key.Length != 64) throw new InvalidDataException("Invalid remote key");
var builder = WebApplication.CreateSlimBuilder(args);
builder.WebHost.UseUrls("http://127.0.0.1:28896");
var app = builder.Build();
app.Use(async (context, next) =>
{
    if (context.Request.Headers.Authorization != "Bearer " + key)
    {
        context.Response.StatusCode = 401;
        return;
    }
    await next();
});
app.MapGet("/", () => Results.Text("Ready"));
app.MapPost("/off", () => Display.SetPower(false));
app.MapPost("/on", () => Display.SetPower(true));
app.Run();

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
