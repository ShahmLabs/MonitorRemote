<#
.SYNOPSIS
Check the local MonitorRemote host and its private status route.
.DESCRIPTION
Check the session, listener and authenticated local status before testing the private route without a credential. Start the installed host only when absent and within the retry budget.
.EXAMPLE
.\Watch-MonitorRemote.ps1
.NOTES
Name: Watch-MonitorRemote.ps1
Component: MonitorRemote
Maintainer: HomeLab
Execution: PowerShell 7 in the signed-in user session
Trigger: \HomeLab\Applications\MonitorRemote\CheckMonitorRemote every two minutes
Parameters: None
Dependencies: MonitorRemote.exe, NetTCPIP, Windows Forms and Tailscale Serve
Permissions: Read the installed local credential and write the watchdog directory
Inputs: Host process, loopback port 28896, status responses and recent restart history
Outputs: Health snapshot and rotated transition history
Logging: D:\AI\MonitorRemote\logs\health.json and transitions.jsonl
ExitCodes: 0 when ready and reachable, 1 on degraded status or an unhandled error
SideEffects: May start the installed host, write health records and display a transition notification.
Recovery: Inspect the last transition and port owner. Resolve authentication or route issues before restarting the host.
#>
$ErrorActionPreference = 'Stop'
$dir = ($env:MONITOR_INSTALL_DIR ?? "$env:ProgramFiles\HomeLab\MonitorRemote")
$exe = "$dir\MonitorRemote.exe"
$coordinator = "$env:LOCALAPPDATA\HomeLab\Coordinator\host\HLV.Coordinator.exe"
$combined = !$env:MONITOR_INSTALL_DIR -and (Test-Path -LiteralPath "$env:LOCALAPPDATA\HomeLab\Coordinator\monitor.enabled")
$sessionHost = 'C:\Program Files\HomeLab\Maintenance\Coordinator\HLV.Coordinator.exe'
if ($combined) { $exe = $coordinator }
$logs = ($env:MONITOR_LOG_DIR ?? 'D:\AI\MonitorRemote\logs')
New-Item -ItemType Directory -Path $logs -Force | Out-Null
$state = "$logs\health.json"
$history = "$logs\transitions.jsonl"
$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$session = [Diagnostics.Process]::GetCurrentProcess().SessionId
$monitorHost = $env:MONITOR_HOST
$settings = Join-Path $PSScriptRoot '..\.env'
if (!$monitorHost -and (Test-Path -LiteralPath $settings)) {
    $monitorHost = (Get-Content -LiteralPath $settings | Where-Object { $_ -like 'MONITOR_HOST=*' }) -replace '^MONITOR_HOST=', ''
}
if ($monitorHost -notmatch '^[a-zA-Z0-9.-]+$' -or !$monitorHost) { throw 'Set MONITOR_HOST to the monitor DNS name' }

function ConvertFrom-MonitorState([string]$json) {
    try { $record = $json | ConvertFrom-Json }
    catch [ArgumentException] { return }
    if ($record.tries -isnot [array]) { return }
    foreach ($stamp in $record.tries) {
        if ($stamp -isnot [long] -or $stamp -gt $now) { return }
    }
    return $record
}
function Get-MonitorHost {
    Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($exe)) -ErrorAction SilentlyContinue | Where-Object {
        $_.SessionId -eq $session -and ($_.Path -eq $exe -or ($combined -and $_.Path -eq $sessionHost)) -and
            (!$combined -or $_.CommandLine -match '(?:^|\s)"?--with-monitor"?(?:\s|$)')
    }
}
function Test-MonitorRoute([string]$uri) {
    try {
        $r = Invoke-WebRequest $uri -NoProxy -MaximumRedirection 0 -TimeoutSec 4 -SkipHttpErrorCheck
        return $r.StatusCode -eq 401
    } catch { return $false }
}
function Get-MonitorStatusState($Response) {
    if ($Response.StatusCode -in 401,403) { return 'auth failed' }
    if ($Response.StatusCode -ne 200) { return 'status unavailable' }
    try { $status = ConvertFrom-Json -InputObject $Response.Content -NoEnumerate -AsHashtable -ErrorAction Stop }
    catch { return 'invalid status' }
    if ($status -isnot [System.Collections.IDictionary] -or $status.power -isnot [string] -or $status.power -cnotin 'on','off','dim','unknown' -or
        $status.version -isnot [long] -or $status.version -lt 0 -or $status.changes -isnot [array]) {
        return 'invalid status'
    }
    return 'ready'
}
$guard = [IO.File]::Open("$logs\watch.lock",'OpenOrCreate','ReadWrite','None')
try {
    $prior = $null
    if (Test-Path $state) {
        $prior = ConvertFrom-MonitorState (Get-Content $state -Raw)
    }
    if ($null -eq $prior -and (Test-Path $history)) {
        $rows = @(Get-Content $history -Tail 4)
        for ($i = $rows.Count - 1; $i -ge 0; $i--) {
            $prior = ConvertFrom-MonitorState $rows[$i]
            if ($null -ne $prior) { break }
        }
    }
    $tries = @($prior.tries | Where-Object { $_ -gt ($now - 1800) })
    $action = 'none'
    $hostState = 'missing'
    $processes = @(Get-MonitorHost)
    if (!$processes.Count) {
        # A display port collision must not block the registered inventory and recovery host.
        $owner = $null
        if ($combined -and (Test-Path -LiteralPath $sessionHost -PathType Leaf)) {
            $scheduler = New-Object -ComObject Schedule.Service
            $scheduler.Connect()
            $task = $scheduler.GetFolder('\HomeLab\AI\OpenCode').GetTask('MonitorSession')
            $registered = $task.Definition.Actions.Item(1)
            if ($registered.Path -ieq $sessionHost -and $registered.Arguments -ceq '--with-monitor --session-owner') {
                $owner = $task
            }
        }
        if ($tries.Count -ge 3) { $hostState='retry limit' }
        elseif (!$owner -and !(Test-Path $exe)) { $hostState='missing executable' }
        elseif (!$owner -and [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners().Port -contains 28896) {
            $hostState='port conflict'
        } else {
            $tries += $now
            $action = 'start'
            try {
                if ($owner) {
                    if ($owner.State -eq 3) { [void]$owner.Run($null) }
                } else {
                    $start = [Diagnostics.ProcessStartInfo]::new($exe)
                    $start.UseShellExecute = $false
                    $start.CreateNoWindow = $true
                    $start.WorkingDirectory = Split-Path -Parent $exe
                    if ($combined) { $start.ArgumentList.Add('--with-monitor') }
                    [Diagnostics.Process]::Start($start).Dispose()
                }
                Start-Sleep -Seconds 2
                $processes = @(Get-MonitorHost)
            } catch { $hostState='start failed' }
        }
    }
    if ($processes.Count -gt 1) { $hostState='duplicate' }
    elseif ($processes.Count -eq 1) {
        $hostState = 'unresponsive'
        # Query just the listener without importing the full NetTCPIP module on every check.
        $owner = Get-CimInstance -Namespace root/StandardCimv2 -ClassName MSFT_NetTCPConnection -Filter "State=2 AND LocalAddress='127.0.0.1' AND LocalPort=28896" -ErrorAction SilentlyContinue
        if ($owner -and $owner.OwningProcess -ne $processes[0].Id) { $hostState='port conflict' }
        elseif ($owner -and (Test-MonitorRoute 'http://127.0.0.1:28896/status')) {
            $hostState = 'auth failed'
            try {
                $key = (Get-Content "$dir\remote.key" -Raw).Trim()
                $hostState = 'status unavailable'
                $r = Invoke-WebRequest http://127.0.0.1:28896/status -SkipHttpErrorCheck -Headers @{Authorization="Bearer $key"} -TimeoutSec 4 -NoProxy -MaximumRedirection 0
                $hostState = Get-MonitorStatusState $r
            } catch { }
        }
    }
    $endpoint = if ($combined) { "https://$($monitorHost):9446/home-link/display/status" }
                else { "https://$($monitorHost):9444/status" }
    $route = if ($hostState -ne 'ready') { 'unchecked' }
             elseif (Test-MonitorRoute $endpoint) { 'reachable' }
             else { 'unreachable' }
    $entry = [ordered]@{time=$now; local=$hostState; route=$route; action=$action; tries=$tries; pid=@($processes.Id)}
    $entry | ConvertTo-Json | Set-Content "$state.tmp"
    Move-Item -LiteralPath "$state.tmp" -Destination $state -Force
    if ($hostState -ne $prior.local -or $route -ne $prior.route -or $action -ne 'none') {
        if ((Test-Path $history) -and (Get-Item $history).Length -gt 512KB) {
            Move-Item -LiteralPath $history -Destination "$history.1" -Force
        }
        $entry | ConvertTo-Json -Compress | Add-Content $history
        if ($prior -or $hostState -ne 'ready' -or $route -ne 'reachable') {
            Add-Type -AssemblyName System.Windows.Forms
            $icon = [Windows.Forms.NotifyIcon]::new()
            try {
                $icon.Icon = [Drawing.SystemIcons]::Information
                $icon.Visible = $true
                $message = "Host $hostState. Tailscale $route."
                if ($action -eq 'start') { $message = "Host restart attempted. $message" }
                $icon.ShowBalloonTip(7000,'Monitor Remote',$message,[Windows.Forms.ToolTipIcon]::Info)
                Start-Sleep -Seconds 8
            } finally { $icon.Dispose() }
        }
    }
    if ($hostState -ne 'ready' -or $route -ne 'reachable') { exit 1 }
} finally { $guard.Dispose() }
