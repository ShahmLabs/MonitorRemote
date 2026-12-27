using System.Runtime.InteropServices;

static class Panel
{
    const byte Power = 0xd6;
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct PhysicalMonitor
    {
        public nint Handle;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Description;
    }

    [DllImport("user32.dll")] static extern nint MonitorFromPoint(long origin, uint flags);
    [DllImport("dxva2.dll")] static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(nint monitor, out uint count);
    [DllImport("dxva2.dll")] static extern bool GetPhysicalMonitorsFromHMONITOR(nint monitor, uint count, out PhysicalMonitor physical);
    [DllImport("dxva2.dll")] static extern bool DestroyPhysicalMonitor(nint handle);
    [DllImport("dxva2.dll")] static extern bool GetVCPFeatureAndVCPFeatureReply(nint handle, byte code, nint type, out uint value, out uint max);
    [DllImport("dxva2.dll")] static extern bool SetVCPFeature(nint handle, byte code, uint value);
    [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint flags);

    public static void WakeSession() => SetThreadExecutionState(2);

    // The primary GF270H supports MCCS power values 01 and 04.
    public static bool? ReadOrSet(bool? on = null)
    {
        if (on == true) WakeSession();
        var primary = MonitorFromPoint(0, 1);
        if (!GetNumberOfPhysicalMonitorsFromHMONITOR(primary, out var count) || count != 1 ||
            !GetPhysicalMonitorsFromHMONITOR(primary, count, out var panel)) return null;
        try
        {
            if (on.HasValue && !SetVCPFeature(panel.Handle, Power, on.Value ? 1u : 4u)) return null;
            for (int attempt = 0; attempt < (on.HasValue ? 6 : 1); attempt++)
            {
                if (on.HasValue) Thread.Sleep(150);
                if (GetVCPFeatureAndVCPFeatureReply(panel.Handle, Power, 0, out var value, out _) &&
                    value is 1 or 4 && (on == null || on == (value == 1))) return value == 1;
            }
            return null;
        }
        finally { DestroyPhysicalMonitor(panel.Handle); }
    }
}
