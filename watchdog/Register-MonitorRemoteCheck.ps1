<#
.SYNOPSIS
Register the limited MonitorRemote watchdog task.
.DESCRIPTION
Install or update CheckMonitorRemote for the current interactive account. Start after one minute and repeat every two minutes.
.EXAMPLE
.\Register-MonitorRemoteCheck.ps1
.NOTES
Name: Register-MonitorRemoteCheck.ps1
Component: MonitorRemote
Maintainer: HomeLab
Execution: Manual PowerShell 7 installation
Trigger: Operator installation or repair
Parameters: None
Dependencies: Windows Task Scheduler, ScheduledTasks module, Windows Script Host and adjacent launcher
Permissions: Register a limited task under the current account in the MonitorRemote scheduler folder
Inputs: Current Windows identity and script directory
Outputs: Registration for CheckMonitorRemote
Logging: PowerShell output and Windows Task Scheduler history
ExitCodes: Returns the registered task on success and throws on registration failure
SideEffects: Replaces the named task and sets a new first run time.
Recovery: Restore the previous task XML, permissions and matching scripts if registration fails.
#>
$ErrorActionPreference='Stop'
$folder='\HomeLab\Applications\MonitorRemote\'
$description=@"
Purpose: Check MonitorRemote health and restart a missing host within its retry limit.
Component: Applications / MonitorRemote
Identity: $([Security.Principal.WindowsIdentity]::GetCurrent().Name) (interactive, limited)
Trigger: Every two minutes. Ignore overlapping runs. Stop after 75 seconds.
Action: $PSScriptRoot\..\LaunchMonitorRemoteCheck.vbs -> $PSScriptRoot\Watch-MonitorRemote.ps1
Dependencies: Windows Script Host, PowerShell 7, installed MonitorRemote host, local credential and Tailscale Serve
Logging: D:\AI\MonitorRemote\logs\health.json and transitions.jsonl
Failure and recovery: Inspect the listener, host state and route. Allow at most three starts in 30 minutes. Resolve conflicts or authentication errors before retrying.
"@
$principal=New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
$action=New-ScheduledTaskAction -Execute "$env:WINDIR\System32\wscript.exe" -Argument ('//B //NoLogo "' + $PSScriptRoot + '\..\LaunchMonitorRemoteCheck.vbs"') -WorkingDirectory $PSScriptRoot
$periodic=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 2)
$settings=New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Seconds 75) -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskPath $folder -TaskName CheckMonitorRemote -Description $description -Principal $principal -Settings $settings -Action $action -Trigger $periodic -Force
