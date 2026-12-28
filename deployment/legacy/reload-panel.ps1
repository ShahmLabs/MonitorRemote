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
Stop-Process -InputObject $process -Force
$process.WaitForExit(5000) | Out-Null
for($i=0;$i -lt 20;$i++){Start-Sleep -Milliseconds 500;$task=Get-ScheduledTask -TaskName StartOpenRGB -TaskPath "\HomeLab\System\Hardware\";if ($task.State -eq "Ready"){Start-ScheduledTask -InputObject $task;return}};throw "task still running"

} catch { $_.Exception.Message | Set-Content "D:\AI\MonitorRemote\staging\rgb-error.txt";exit 1 }
