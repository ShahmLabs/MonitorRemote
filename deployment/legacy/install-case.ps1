param([switch]$Apply, [Parameter(Mandatory)][ValidateRange(1,2147483647)][int]$ControllerId, [Parameter(Mandatory)][ValidateRange(1,2147483647)][int]$GuiId)
if (-not $Apply) { throw "Historical deployment only. Review pinned hashes and paths before using -Apply." }
try {
$ErrorActionPreference='Stop'
$old=Get-CimInstance Win32_Process -Filter "ProcessId=$ControllerId"
$gui=Get-CimInstance Win32_Process -Filter "ProcessId=$GuiId"
if ($old.Name -ne 'pwsh.exe' -or $old.ExecutablePath -ne 'C:\Program Files\PowerShell\7\pwsh.exe' -or
    $old.CommandLine -notmatch '(?i)\\(OpenRGB\\Monitor-?OpenRGBDisplay|OpenRGB-Controller\\Controller)\.ps1"?\s*$' -or
    $gui.ExecutablePath -ne 'C:\Program Files\OpenRGB\OpenRGB.exe' -or $gui.SessionId -ne $old.SessionId -or
    $old.SessionId -ne [Diagnostics.Process]::GetCurrentProcess().SessionId) {throw 'not the original OpenRGB controller'}
$new=Get-ScheduledTask -TaskName StartOpenRGB -TaskPath '\HomeLab\System\Hardware\'
if ($new.State -ne 'Running' -or $new.Actions.Arguments -ne '//B //Nologo "D:\Scripts\TaskLaunchers\OpenRGBController.vbs"'){throw 'task changed'}
if ((Get-FileHash 'D:\Scripts\OpenRGB\MonitorOpenRGBDisplay.ps1').Hash -ne '5F47229DE1673CDB3CACA4E192C11E04105AE470B5D4205652EC27D2C7BA83FA' -or (Get-FileHash 'D:\Scripts\TaskLaunchers\OpenRGBController.vbs').Hash -ne 'ED7D97CA4FB13D6952607C0534ED6E285E2DFD1BD2A379FF217D829B93B80ED3'){throw 'reviewed files changed'}
$process=Get-Process -Id $old.ProcessId
if ($process.StartTime -ne $old.CreationDate -and [Math]::Abs(($process.StartTime-$old.CreationDate).TotalSeconds) -gt 1){throw 'process changed'}

$ErrorActionPreference='Stop'
$dir='C:\Program Files\HomeLab\MonitorRemote'
$src='D:\AI\MonitorRemote\staging\case'
$dst="$dir\MonitorRemote.dll"
$old='0938E1BBAB5A0774AEB16336AFD637A13473DC796C4CC33DFD254CEC3F39C2B9'
$new='E9BDD867A9EBED9C87872A250FEDAE459D085A637ADB95D272BB79AAB7638FAF'
$backup="$dir\MonitorRemote.dll.before-case"
if ((Get-FileHash $dst).Hash -ne $old -or (Get-FileHash "$src\MonitorRemote.dll").Hash -ne $new -or (Test-Path -LiteralPath $backup)){throw 'unexpected build'}
$hostProcess=@(Get-Process -Name MonitorRemote | Where-Object {$_.Path -eq "$dir\MonitorRemote.exe" -and $_.SessionId -eq [Diagnostics.Process]::GetCurrentProcess().SessionId})
if ($hostProcess.Count -ne 1){throw 'host mismatch'}
Copy-Item -LiteralPath $dst -Destination $backup
if ((Get-FileHash $backup).Hash -ne $old){throw 'backup failed'}
Stop-Process -InputObject $hostProcess[0] -Force
$hostProcess[0].WaitForExit(7000) | Out-Null
try {
    Copy-Item -LiteralPath "$src\MonitorRemote.dll" -Destination $dst -Force
    if ((Get-FileHash $dst).Hash -ne $new){throw 'verification failed'}
} catch {
    Copy-Item -LiteralPath $backup -Destination $dst -Force
    throw
}

Get-ScheduledTask -TaskName CheckMonitorRemote | Start-ScheduledTask
Stop-Process -InputObject $process -Force
$process.WaitForExit(5000) | Out-Null
for($i=0;$i -lt 20;$i++){Start-Sleep -Milliseconds 500;$task=Get-ScheduledTask -TaskName StartOpenRGB -TaskPath "\HomeLab\System\Hardware\";if ($task.State -eq "Ready"){Start-ScheduledTask -InputObject $task;return}};throw "task still running"

} catch { ($_.ScriptStackTrace + $_.Exception.Message) | Set-Content "D:\AI\MonitorRemote\staging\case-error.txt";exit 1 }
