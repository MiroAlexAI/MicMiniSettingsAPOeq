# Re-enable the mic receiver if Windows shows it as disabled (CM_PROB_DISABLED), then report status.
param([string]$InstanceId = 'USB\VID_8087&PID_1024\LTJPXDJ9LD')
[Console]::OutputEncoding = [Text.Encoding]::GetEncoding(866)
$out = & pnputil.exe /enable-device $InstanceId 2>&1
$code = $LASTEXITCODE
[Console]::OutputEncoding = [Text.Encoding]::UTF8
"pnputil /enable-device -> exit code $code"
$out | ForEach-Object { '   ' + $_ }
Start-Sleep -Seconds 5
'--- now ---'
Get-PnpDevice -InstanceId 'USB\VID_8087&PID_1024\LTJPXDJ9LD', 'USB\VID_8087&PID_1024&MI_00\7&5BCF813&0&0000', 'USB\VID_8087&PID_1024&MI_02\7&5BCF813&0&0002' -ErrorAction SilentlyContinue |
    Format-Table -AutoSize Status, Problem, Class, FriendlyName | Out-String -Width 160
