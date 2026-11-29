# Read-only: full FxProperties of the Realtek capture endpoint vs the working micMini, to see what differs
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$fxBase = 'SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture'
$hb = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
foreach ($g in '7D895B34-0FC5-45C5-996D-781E578B11F0', 'B69780FA-B021-4D10-9D3B-F37421741C95') {
    "=== $g ==="
    $fx = $hb.OpenSubKey("$fxBase\{$g}\FxProperties")
    if (-not $fx) { '  (no FxProperties key)'; continue }
    foreach ($v in $fx.GetValueNames()) {
        $val = $fx.GetValue($v)
        $kind = $fx.GetValueKind($v)
        $text = if ($val -is [byte[]]) { ($val | ForEach-Object { $_.ToString('x2') }) -join ' ' } elseif ($val -is [array]) { $val -join ',' } else { "$val" }
        '   {0,-52} [{1}] {2}' -f $v, $kind, $text
    }
    $fx.Close()
}
$hb.Close()

'--- who owns the CLSIDs mentioned? ---'
foreach ($cls in 'EACD2258-FCAC-4FF4-B36D-419E924A6D79', 'EC1CC9CE-FAED-4822-828A-82A81A6F018F') {
    $k = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64).OpenSubKey("SOFTWARE\Classes\CLSID\{$cls}\InprocServer32")
    if ($k) { "{$cls} -> " + $k.GetValue('') }
}
