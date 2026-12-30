' Name: LaunchMonitorRemoteCheck.vbs
' Component: MonitorRemote
' Summary: Launch the MonitorRemote health check without a console.
' Description: Wait for the PowerShell child and propagate its exit status.
' Maintainer: HomeLab
' Execution: Windows Script Host, interactive user
' Trigger: \HomeLab\Applications\MonitorRemote\CheckMonitorRemote every two minutes
' Parameters: None
' Dependencies: WScript.Shell, PowerShell 7 and Watch-MonitorRemote.ps1
' Permissions: Read and run the adjacent script under the signed-in account
' Inputs: The watchdog script in the watchdog folder
' Outputs: Child exit status
' Logging: Child health snapshot and transition log under D:\AI\MonitorRemote\logs
' ExitCodes: Preserves the child exit code. A launch failure raises a script error.
' SideEffects: Starts one hidden PowerShell process and waits for it.
' Recovery: Check the PowerShell installation and run Watch-MonitorRemote.ps1 interactively.
' Example: wscript.exe //B //NoLogo LaunchMonitorRemoteCheck.vbs
Option Explicit
Dim shell, script
Set shell = CreateObject("WScript.Shell")
script = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName) & "\watchdog\Watch-MonitorRemote.ps1"
WScript.Quit shell.Run("""C:\Program Files\Python313\pythonw.exe"" -I -S -B -c ""import subprocess as s,sys;sys.exit(s.call(sys.argv[1:], creationflags=s.CREATE_NO_WINDOW))"" ""C:\Program Files\PowerShell\7\pwsh.exe"" -NoProfile -NonInteractive -File """ & script & """", 0, True)
