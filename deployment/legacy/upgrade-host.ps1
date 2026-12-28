param([switch]$Apply)
if (-not $Apply) { throw "Historical deployment only. Review pinned hashes and paths before using -Apply." }
$ErrorActionPreference='Stop'
$dir='C:\Program Files\HomeLab\MonitorRemote'
$src='D:\AI\MonitorRemote\staging\host'
$dst="$dir\MonitorRemote.dll"
$old='FC059917A60355C8B076FB790FA1AF592B6A35A3F4961095D543525DF9012D3E'
$new='001C231EBB39270FF0702C231DDA556B197A9788442BAEAB4613044CFE5882C0'
$backup="$dir\MonitorRemote.dll.before-status"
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
