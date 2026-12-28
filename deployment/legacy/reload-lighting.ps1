param([switch]$Apply, [Parameter(Mandatory)][ValidateRange(1,2147483647)][int]$ControllerId, [Parameter(Mandatory)][ValidateRange(1,2147483647)][int]$GuiId)
if (-not $Apply) { throw "Historical deployment only. Review pinned hashes and paths before using -Apply." }
$ErrorActionPreference='Stop'
$old=Get-CimInstance Win32_Process -Filter "ProcessId=$ControllerId"
$gui=Get-CimInstance Win32_Process -Filter "ProcessId=$GuiId"
if ($old.Name -ne 'pwsh.exe' -or $old.ExecutablePath -ne 'C:\Program Files\PowerShell\7\pwsh.exe' -or
    $old.CommandLine -notmatch '(?i)\\(OpenRGB\\Monitor-?OpenRGBDisplay|OpenRGB-Controller\\Controller)\.ps1"?\s*$' -or
    $gui.ExecutablePath -ne 'C:\Program Files\OpenRGB\OpenRGB.exe' -or $gui.ParentProcessId -ne $old.ProcessId -or
    $old.SessionId -ne [Diagnostics.Process]::GetCurrentProcess().SessionId) {throw 'not the original OpenRGB controller'}
$new=Get-ScheduledTask -TaskName StartOpenRGB -TaskPath '\HomeLab\System\Hardware\'
if ($new.State -ne 'Ready' -or $new.Actions.Arguments -ne '//B //Nologo "D:\Scripts\TaskLaunchers\OpenRGBController.vbs"'){throw 'task changed'}
if ((Get-FileHash 'D:\Scripts\OpenRGB\MonitorOpenRGBDisplay.ps1').Hash -ne '2D5E0005A654753BEF382208FE362040BCEF3BA6074C1A307464A185353F5771' -or (Get-FileHash 'D:\Scripts\TaskLaunchers\OpenRGBController.vbs').Hash -ne 'ED7D97CA4FB13D6952607C0534ED6E285E2DFD1BD2A379FF217D829B93B80ED3'){throw 'reviewed files changed'}
$process=Get-Process -Id $old.ProcessId
if ($process.StartTime -ne $old.CreationDate -and [Math]::Abs(($process.StartTime-$old.CreationDate).TotalSeconds) -gt 1){throw 'process changed'}
Stop-Process -InputObject $process -Force
$process.WaitForExit(5000) | Out-Null
Start-ScheduledTask -InputObject $new
