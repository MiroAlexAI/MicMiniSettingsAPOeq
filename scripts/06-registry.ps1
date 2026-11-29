[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
# Read-only registry dump: endpoint (MMDevices) + driver class key of the USB mic

function Dump-Key([string]$path, [int]$indent = 0) {
    if (-not (Test-Path -LiteralPath $path)) { (' ' * $indent) + "(missing) $path"; return }
    $key = Get-Item -LiteralPath $path
    (' ' * $indent) + '[' + $path + ']'
    foreach ($name in $key.GetValueNames()) {
        $v = $key.GetValue($name, $null, 'DoNotExpandEnvironmentNames')
        $kind = $key.GetValueKind($name)
        if ($v -is [byte[]]) { $s = ($v | ForEach-Object { $_.ToString('x2') }) -join ' ' } else { $s = "$v" }
        (' ' * ($indent + 2)) + "$name = [$kind] $s"
    }
    foreach ($sub in $key.GetSubKeyNames()) { Dump-Key ($path + '\' + $sub) ($indent + 2) }
}

$mm = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture'
$mic = '{B69780FA-B021-4D10-9D3B-F37421741C95}'
'########## Mic endpoint (MMDevices) ##########'
Dump-Key "$mm\$mic"

'########## MEDIA class driver key of USB.MIC ##########'
$enum = 'HKLM:\SYSTEM\CurrentControlSet\Enum\USB\VID_8087&PID_1024&MI_00\7&5BCF813&0&0000'
$driver = (Get-ItemProperty -LiteralPath $enum -ErrorAction SilentlyContinue).Driver
"Driver key: $driver"
if ($driver) {
    Dump-Key "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$driver"
}

'########## Device enum keys of the mic (audio + HID) ##########'
Dump-Key $enum
Dump-Key 'HKLM:\SYSTEM\CurrentControlSet\Enum\USB\VID_8087&PID_1024&MI_02\7&5BCF813&0&0002'
Dump-Key 'HKLM:\SYSTEM\CurrentControlSet\Enum\HID\VID_8087&PID_1024&MI_02\8&18BEFA8D&0&0000'
Dump-Key 'HKLM:\SYSTEM\CurrentControlSet\Enum\USB\VID_8087&PID_1024\LTJPXDJ9LD'
