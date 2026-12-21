# Monitor Remote recovery

The existing Startup shortcut launches the installed Windows host at sign-in. Run register-watchdog.ps1 in PowerShell 7 under the interactive account to install the separate limited CheckMonitorRemote task. Every two minutes it checks the current session and loopback listener before authenticating locally. The Tailscale Serve check expects an unauthenticated 401. It sends no secret to the proxy and never changes display power.

If the process is absent and port 28896 is free, the task launches the installed WinExe. It permits three attempts in a rolling 30 minutes. A port conflict, authentication error, live unresponsive process or Tailscale failure raises a separate diagnostic without killing a process. Windows notification balloons and a rotating transition log record status changes. See D:\AI\MonitorRemote\logs\health.json and transitions.jsonl. Windows may suppress balloons.

For maintenance disable CheckMonitorRemote under \HomeLab\Applications\MonitorRemote\ before closing the host, then re-enable it. Unregister only that task to revert to the original startup behavior.

On 22 December 2026 the host was missing while Serve still pointed to port 28896. The original exit reason was not available in Application crash events. After deliberate termination of the verified host process, manually triggering the registered task restored both probes in about five seconds. This excludes the normal two-minute polling interval. The gateway stayed healthy and AWAC kept the same 4B residency epoch.
