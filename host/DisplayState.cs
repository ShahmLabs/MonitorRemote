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

    public DisplayState()
    {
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
            if (power == next) return 0;
            power = next;
            if (changes.Count == 64) changes.Dequeue();
            changes.Enqueue(new Change(DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(), power));
        }
        return 0;
    }

    public object Snapshot(int version)
    {
        lock (changes) return new { power, version, changes = changes.ToArray() };
    }

    public void Dispose()
    {
        if (registration != 0) PowerSettingUnregisterNotification(registration);
        GC.KeepAlive(callback);
    }
}
