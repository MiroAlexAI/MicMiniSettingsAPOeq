# Read-only: is the mic receiver present right now?
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Get-PnpDevice -InstanceId 'USB\VID_8087&PID_1024\LTJPXDJ9LD', 'USB\VID_8087&PID_1024&MI_00\7&5BCF813&0&0000', 'USB\VID_8087&PID_1024&MI_02\7&5BCF813&0&0002' -ErrorAction SilentlyContinue |
    Format-Table -AutoSize Status, Problem, Class, FriendlyName, InstanceId | Out-String -Width 200
'--- endpoints (all states) mentioning USB.MIC ---'
Get-PnpDevice -Class AudioEndpoint -ErrorAction SilentlyContinue |
    Where-Object { $_.FriendlyName -match 'МИНИ' } |
    Format-Table -AutoSize Status, FriendlyName | Out-String -Width 200
'--- WM_DEVICECHANGE style check: current USB devices with VID_8087 ---'
Get-PnpDevice -PresentOnly | Where-Object { $_.InstanceId -like 'USB\VID_8087*' } | Format-Table -AutoSize Status, Class, FriendlyName | Out-String -Width 200
