param([switch]$Apply)
if (-not $Apply) { throw "Historical deployment only. Review pinned hashes and paths before using -Apply." }
$ErrorActionPreference="Stop"
$dir='C:\Program Files\HomeLab\MonitorRemote'
$src='D:\AI\MonitorRemote\staging\sync'
$dst="$dir\MonitorRemote.dll"
$old='E9BDD867A9EBED9C87872A250FEDAE459D085A637ADB95D272BB79AAB7638FAF'
$new='A9B913B25190161F2723033D255587176BBCEAF63D37D63D62E9B0DB4E0EFD6B'
$backup="$dir\MonitorRemote.dll.before-sync"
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
