using System.Runtime.InteropServices;

sealed class DisplayState : IDisposable
{
    delegate uint Callback(nint context, uint type, nint setting);
    [StructLayout(LayoutKind.Sequential)]
    struct Subscription { public nint Callback, Context; }

    [DllImport("powrprof.dll")]
    static extern uint PowerSettingRegisterNotification(ref Guid setting, uint flags,
        ref Subscription subscription, out nint handle);
    [DllImport("powrprof.dll")]
    static extern uint PowerSettingUnregisterNotification(nint handle);

    readonly Callback callback;
    readonly nint registration;
    readonly Queue<Change> changes = new();
    record Change(long Time, string Power);
    string power = "unknown";

    readonly object panelLock = new();
    readonly EventWaitHandle? dark;
    readonly Timer? checkWake;
    bool disposed;
    bool switching;
    bool panelOff;
    string session = "unknown";

    public DisplayState(bool probe)
    {
        if (!probe)
        {
            dark = new EventWaitHandle(false, EventResetMode.ManualReset, @"Local\MonitorRemotePanelOff");
            checkWake = new Timer(_ => CheckWake(), null, Timeout.Infinite, Timeout.Infinite);
            lock (panelLock) UpdatePanel(Panel.ReadOrSet() == false);
        }
        var sessionDisplay = new Guid("2b84c20e-ad23-4ddf-93db-05ffbd7efca5");
        callback = Changed;
        var subscription = new Subscription { Callback = Marshal.GetFunctionPointerForDelegate(callback) };
        if (PowerSettingRegisterNotification(ref sessionDisplay, 2, ref subscription, out registration) != 0)
            registration = 0;
    }

    uint Changed(nint context, uint type, nint setting)
    {
        // PBT_POWERSETTINGCHANGE carries a GUID, the byte count and a DWORD.
        if (type != 0x8013 || setting == 0 || Marshal.ReadInt32(setting, 16) != 4) return 0;
        var next = Marshal.ReadInt32(setting, 20) switch { 0 => "off", 1 => "on", 2 => "dim", _ => "unknown" };
        lock (changes)
        {
            // This PC maps the case button to display-off and has both display timeouts disabled.
            // Ignore the initial state and never toggle on a Windows input wake.
            if (dark != null && !switching && next == "off" && session is "on" or "dim")
            {
                switching = true;
                // Lighting should follow the press even while the display link is unavailable.
                if (panelOff) dark.Reset();
                else dark.Set();
                ThreadPool.QueueUserWorkItem(_ => ToggleFromCase());
            }
            session = next;
            if (!switching) Publish();
        }
        return 0;
    }

    void Publish()
    {
        var next = panelOff ? "off" : session;
        if (power == next) return;
        power = next;
        if (changes.Count == 64) changes.Dequeue();
        changes.Enqueue(new Change(DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(), power));
    }

    void UpdatePanel(bool off)
    {
        lock (changes)
        {
            panelOff = off;
            checkWake!.Change(off ? 1500 : Timeout.Infinite, Timeout.Infinite);
            if (off) dark!.Set();
            else dark!.Reset();
            Publish();
        }
    }

    // The case button can wake the panel while Windows is still restoring DDC access.
    void CheckWake()
    {
        lock (panelLock)
        {
            lock (changes) if (disposed || switching || !panelOff) return;
            if (Panel.ReadOrSet() == true) UpdatePanel(false);
            else checkWake!.Change(1500, Timeout.Infinite);
        }
    }

    void ToggleFromCase()
    {
        lock (panelLock)
        {
            if (disposed) return;
            // Restore the Windows video signal so the next press generates another off edge.
            Panel.WakeSession();
            bool target = panelOff;
            // Avoid writing during link retraining, then reacquire the handle on retries.
            Thread.Sleep(400);
            bool? confirmed = null;
            for (int attempt = 0; attempt < 5; attempt++)
            {
                confirmed = Panel.ReadOrSet(target);
                if (confirmed == target) break;
                Thread.Sleep(350);
            }
            confirmed ??= Panel.ReadOrSet();
            lock (changes)
            {
                switching = false;
                UpdatePanel(confirmed.HasValue ? !confirmed.Value : panelOff);
            }
        }
    }

    public IResult SetPower(bool on)
    {
        lock (panelLock)
        {
            if (on) dark!.Reset();
            else dark!.Set();
            if (Panel.ReadOrSet(on) != on)
            {
                var current = Panel.ReadOrSet();
                UpdatePanel(current.HasValue ? !current.Value : panelOff);
                return Results.StatusCode(503);
            }
            UpdatePanel(!on);
            return Results.Ok();
        }
    }

    public object Snapshot(int version)
    {
        lock (changes) return new { power, version, changes = changes.ToArray() };
    }

    public void Dispose()
    {
        if (registration != 0) PowerSettingUnregisterNotification(registration);
        lock (panelLock)
        {
            disposed = true;
            checkWake?.Dispose();
            dark?.Dispose();
        }
        GC.KeepAlive(callback);
    }
}
