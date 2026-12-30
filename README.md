# Monitor Remote recovery

**Retired.** [Home Link](https://github.com/ShahmLabs/Assistant) now provides the Android controls. [HomeLab Visualiser](https://github.com/ShahmLabs/HomeLabVisualiser) owns the PC display listener and its independent health check. The current route uses the shared gateway on port 9446. The installation instructions below describe the historical standalone release. Running the old registration script would replace the current check.

## Status, alerts and updates

Monitor Remote 1.4 uses the private HTTPS route on port 9444. Off puts the primary GF270H in DDC/CI power mode 04 and On restores mode 01. Each command requires hardware confirmation or returns 503. Windows input keeps working. The PC case button is mapped to Turn off the display. Both display timers are disabled on this PC. A Windows session transition to off toggles panel power and restores the Windows video signal for the next press. Other software issuing a Windows display-off command can trigger the same toggle. A keyboard or mouse wake cannot. The OpenRGB controller reads the session event Local\MonitorRemotePanelOff. Otherwise status follows normal Windows display changes. The host reads panel state at startup. The host retains up to 64 transitions in memory and discards them on exit. Run the published host with `dotnet MonitorRemote.dll --probe` to test the display callback and authentication on an ephemeral loopback port with a temporary credential. The probe exposes no power commands.

Foreground and background checks share the newest result by request start time. A late check cannot overwrite a more recent reading or trigger a stale connection notification. After a power request, the app checks status immediately. If the host cannot confirm a panel change but is reachable, the app suggests checking monitor power and DDC/CI.

While visible the app checks every four seconds and backs off to 30 seconds during a connection failure. Only status checks retry. In the background Android schedules a persisted job at 15-minute intervals. Doze and battery restrictions can delay these checks. Allow notifications to see display transitions, outages, recovery and available updates. Short outages between checks may be missed.

Build with `gradlew.bat :app:assembleDebug` for local testing. Configure the HTTPS hostname and 64-character server key in Connection. Store the matching remote.key beside the Windows host. Keep both the key and your signing keystore private. The public APK contains no server key.

After verifying the signer, application ID and increased version code, publish MonitorRemote.apk under D:\AI\MonitorRemote\release, then write its decimal version code to MonitorRemote.apk.version. On the phone tap Install update. Android may require allowing this installation source first. The app verifies the identity, version and signing certificate before handing the package to Android for confirmation.

For host rollback, suspend CheckMonitorRemote, stop only the installed MonitorRemote process and restore MonitorRemote.dll.before-sync over MonitorRemote.dll in the protected installation directory. Re-enable and run CheckMonitorRemote as the signed-in user. That version lacks delayed case-button wake reconciliation. Keep the current credential. Remove the published version file to withdraw a release. For Android rollback, publish the previous source with a higher version code and the same signer.

## Windows watchdog

Run the registration script from [watchdog](watchdog). Keep the launcher and worker beside it when deploying.

The existing Startup shortcut launches the installed Windows host at sign-in. Run `Register-MonitorRemoteCheck.ps1` in PowerShell 7 under the interactive account to install the separate limited CheckMonitorRemote task. The task calls LaunchMonitorRemoteCheck.vbs, which waits for Watch-MonitorRemote.ps1 and returns its exit code. Every two minutes the worker checks the current session and loopback listener before authenticating locally. The watchdog checks the same /status path as the Android app. It requires a recognized power state, a nonnegative version code and a changes array. It distinguishes failed authentication, an unavailable endpoint and malformed status. The Tailscale Serve check expects an unauthenticated 401 on /status. It sends no secret to the proxy and never changes display power.

A missing or malformed health snapshot triggers a search of the four most recent transition records for valid restart timestamps. The watchdog filters expired attempts as usual and rewrites the snapshot after probing. If all four records are unusable, the attempt history starts empty. To roll back this reader, restore the contents of watchdog.ps1 from c248847 into Watch-MonitorRemote.ps1 after verifying that health.json is valid. No task registration change is needed.

If the process is absent and port 28896 is free, the task launches the installed WinExe. It permits three attempts in a rolling 30 minutes. A port conflict, authentication error, live unresponsive process or Tailscale failure raises a separate diagnostic without killing a process. Windows notification balloons and a rotating transition log record status changes. See D:\AI\MonitorRemote\logs\health.json and transitions.jsonl. Windows may suppress balloons.

For maintenance disable CheckMonitorRemote under \HomeLab\Applications\MonitorRemote\ before closing the host, then re-enable it. Unregister only that task to revert to the original startup behavior.

On 22 December 2026 the host was missing while Serve still pointed to port 28896. The original exit reason was not available in Application crash events. After deliberate termination of the verified host process, manually triggering the registered task restored both probes in about five seconds. This excludes the normal two-minute polling interval. The gateway stayed healthy and AWAC kept the same 4B residency epoch.

## Credential rotation · 22 December 2026

Version 1.2 (code 3) uses the rotated key. Loopback and Tailscale both returned 401 to the previous credential and 200 to the new one. The signed APK served through the private route matched the USB-installed release. Existing installations with the retired key cannot download updates through the authenticated endpoint. For recovery, install `D:\AI\MonitorRemote\release\MonitorRemote.apk` over an already paired encrypted ADB connection or USB. The historical `staging\installed.apk` is version 1.0 and `staging\received.apk` is 1.1. Both predate rotation. To revert application code, rebuild it with the current key and a higher version code. Keep the retired key invalid.

The MonitorRemote project and D:/AI/MonitorRemote both restrict inherited access to the owner, Administrators and SYSTEM. Keep those permissions when restoring. Before publishing verify the build tree, local keys and release directory have no additional grants. Never copy a release to a shared location.

## Update verification · 22 December 2026

Version 1.3 (code 4) passed the offline release build and release lint. Twelve JVM checks against the release classes covered command and connection messages and late results. The signer, package ID and permissions matched 1.2. The private Tailscale download matched the signed APK and denied an unauthenticated GET. No power command was used. The Galaxy received 1.3 over paired Wireless debugging. Its installed APK hash matched the signed release. A cold launch showed Display on and PC connected. Notifications were permitted and periodic job 9444 was persisted. The owner deferred the physical off/on test. Notification delivery and reconnection after an outage still need confirmation on 1.3. To withdraw the offer for phones on 1.2, restore the private staging/MonitorRemote-1.2.apk and publish version code 3.

## Historical deployment scripts

[Legacy installers and lighting reloads](deployment/legacy) document earlier upgrades. They target specific build hashes and can stop the host or lighting controller. They require explicit `-Apply` and, for lighting changes, the current controller and GUI process IDs. Keep the hash checks in place. These scripts are separate from the current installation procedure.

Copy [.env.example](.env.example) to .env beside the task launcher. Set MONITOR_HOST to the DNS name only. A process environment variable of the same name takes precedence. The watchdog uses HTTPS on port 9444.
