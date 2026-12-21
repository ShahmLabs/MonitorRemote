Option Explicit
Dim shell
Set shell = CreateObject("WScript.Shell")
WScript.Quit shell.Run("""C:\Program Files\PowerShell\7\pwsh.exe"" -NoProfile -NonInteractive -File ""D:\Projects\MonitorRemote\watchdog.ps1""", 0, True)
