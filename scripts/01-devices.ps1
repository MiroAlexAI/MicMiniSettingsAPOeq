[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$classes = 'AudioEndpoint', 'MEDIA', 'USB', 'HIDClass', 'Camera', 'Bluetooth', 'Net', 'Ports', 'DiskDrive'
Get-PnpDevice -PresentOnly |
    Where-Object { $classes -contains $_.Class -or $_.FriendlyName -match 'audio|mic|sound' } |
    Sort-Object Class, FriendlyName |
    Format-Table -AutoSize Class, Status, FriendlyName, InstanceId |
    Out-String -Width 250
