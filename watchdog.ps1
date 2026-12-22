$ErrorActionPreference = 'Stop'
$dir = 'C:\Program Files\HomeLab\MonitorRemote'
$exe = "$dir\MonitorRemote.exe"
$logs = 'D:\AI\MonitorRemote\logs'
New-Item -ItemType Directory -Path $logs -Force | Out-Null
$state = "$logs\health.json"
$history = "$logs\transitions.jsonl"
$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$session = [Diagnostics.Process]::GetCurrentProcess().SessionId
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
    Get-Process -Name MonitorRemote -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe -and $_.SessionId -eq $session }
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
        if ($tries.Count -ge 3) { $hostState='retry limit' }
        elseif (!(Test-Path $exe)) { $hostState='missing executable' }
        elseif ([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners().Port -contains 28896) {
            $hostState='port conflict'
        } else {
            $tries += $now
            $action = 'start'
            try {
                Start-Process -FilePath $exe -WorkingDirectory $dir -WindowStyle Hidden
                Start-Sleep -Seconds 2
                $processes = @(Get-MonitorHost)
            } catch { $hostState='start failed' }
        }
    }
    if ($processes.Count -gt 1) { $hostState='duplicate' }
    elseif ($processes.Count -eq 1) {
        $hostState = 'unresponsive'
        $owner = Get-NetTCPConnection -State Listen -LocalAddress 127.0.0.1 -LocalPort 28896 -ErrorAction SilentlyContinue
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
    $route = if ($hostState -ne 'ready') { 'unchecked' }
             elseif (Test-MonitorRoute 'https://pc.example.invalid:9444/status') { 'reachable' }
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
