# Restart the Windows Audio service so the audio engine re-reads the endpoint effect registration.
# Audio is interrupted for a few seconds. Optionally also restart the endpoint builder (-WithBuilder).
param([switch]$WithBuilder)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'
'before:'
Get-Service Audiosrv, AudioEndpointBuilder | Format-Table -AutoSize Status, Name | Out-String -Width 120
$sw = [Diagnostics.Stopwatch]::StartNew()
if ($WithBuilder) {
    Stop-Service Audiosrv -Force
    Stop-Service AudioEndpointBuilder -Force
    Start-Sleep -Seconds 1
    Start-Service AudioEndpointBuilder
    Start-Sleep -Seconds 1
    Start-Service Audiosrv
} else {
    Stop-Service Audiosrv -Force
    Start-Sleep -Seconds 1
    Start-Service Audiosrv
}
$sw.Stop()
'restarted in {0:0.0} s' -f $sw.Elapsed.TotalSeconds
Start-Sleep -Seconds 3
'after:'
Get-Service Audiosrv, AudioEndpointBuilder | Format-Table -AutoSize Status, Name | Out-String -Width 120
'audiodg.exe running: ' + [bool](Get-Process audiodg -ErrorAction SilentlyContinue)
