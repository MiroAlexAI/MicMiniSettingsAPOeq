# Experiments to make Equalizer APO live on the Realtek capture endpoint (its vendor FX machinery sits in
# FxProperties). Each step: modify, backup first, restart Audiosrv, then verify with scripts\43-verify-all.ps1.
# Step A: add {911dff54-...},2 = 1 (present on the working micMini endpoint).
# Step B: remove the vendor mode/effect lists (,14/15/17 of d04e05a6, d3993a3f lists, 0f8412d3) - only if -StepB.
# The full original FxProperties content is saved to a backup file before any change.
param(
    [ValidateSet('A', 'B', 'Restore')]
    [string]$Step = 'A'
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$sub = 'SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture\{7D895B34-0FC5-45C5-996D-781E578B11F0}\FxProperties'
$backup = 'C:\Users\User13\.zcode\workspace\d3769e72-1bcc-453c-994d-872a310ee071\mic-audio\realtek-fx-backup.txt'
$hb = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
$k = $hb.OpenSubKey($sub)   # read handle; changes go through the raw API below

if ($Step -eq 'Restore') {
    foreach ($line in Get-Content $backup -Encoding UTF8) {
        if ($line -match '^(.*?)\t\[(\w+)\]\t(.*)$') {
            $name = $Matches[1]; $kind = $Matches[2]; $data = $Matches[3]
            switch ($kind) {
                'String' { $k.SetValue($name, $data, 'String') }
                'DWord' { $k.SetValue($name, [int]$data, 'DWord') }
                'MultiString' { $k.SetValue($name, ($data -split ','), 'MultiString') }
                'Binary' { $k.SetValue($name, (($data -split ' ') | ForEach-Object { [byte]('0x' + $_) }), 'Binary') }
                'QWord' { $k.SetValue($name, [long]$data, 'QWord') }
                'ExpandString' { $k.SetValue($name, $data, 'ExpandString') }
            }
        }
    }
    'values restored from backup'
    $k.Close(); $hb.Close()
    exit
}

# backup (read handle: Administrators have no write handle here, only raw KEY_SET_VALUE works for changes)
if (-not (Test-Path -LiteralPath $backup) -or ((Get-Item -LiteralPath $backup).Length -lt 100)) {
    $lines = @()
    foreach ($v in $k.GetValueNames()) {
        $kind = $k.GetValueKind($v); $val = $k.GetValue($v)
        $text = if ($val -is [byte[]]) { ($val | ForEach-Object { $_.ToString('x2') }) -join ' ' } elseif ($val -is [array]) { $val -join ',' } else { "$val" }
        $lines += '{0}`t[{1}]`t{2}' -f $v, $kind, $text
    }
    [IO.File]::WriteAllLines($backup, $lines, (New-Object Text.UTF8Encoding $true))
    "backup written: $backup ($($lines.Count) values)"
} else { "backup already exists: $backup" }

# the writer the MMDevices ACL accepts
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class RegFx45
{
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
    static extern int RegOpenKeyEx(IntPtr hKey, string sub, int options, int sam, out IntPtr result);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
    static extern int RegSetValueEx(IntPtr hKey, string name, int reserved, int type, byte[] data, int size);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
    static extern int RegDeleteValue(IntPtr hKey, string name);
    [DllImport("advapi32.dll")]
    static extern int RegCloseKey(IntPtr hKey);
    static IntPtr HKLM = new IntPtr(unchecked((int)0x80000002));
    public static int SetDword(string sub, string name, int value)
    {
        IntPtr h; int e = RegOpenKeyEx(HKLM, sub, 0, 2, out h);
        if (e != 0) return e;
        byte[] d = BitConverter.GetBytes(value);
        e = RegSetValueEx(h, name, 0, 4, d, d.Length);
        RegCloseKey(h); return e;
    }
    public static int Delete(string sub, string name)
    {
        IntPtr h; int e = RegOpenKeyEx(HKLM, sub, 0, 2, out h);
        if (e != 0) return e;
        e = RegDeleteValue(h, name);
        RegCloseKey(h); return e;
    }
}
'@ -Language CSharp

if ($Step -eq 'A') {
    $e = [RegFx45]::SetDword($sub, '{911dff54-0b79-4e96-b3de-577f235b619b},2', 1)
    "step A: {911dff54},2=1 -> error $e"
}
if ($Step -eq 'B') {
    foreach ($name in @('{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},14', '{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},15', '{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},17',
            '{d3993a3f-99c2-4402-b5ec-a92a0367664b},6', '{d3993a3f-99c2-4402-b5ec-a92a0367664b},7', '{d3993a3f-99c2-4402-b5ec-a92a0367664b},9',
            '{0f8412d3-dc5c-4db3-b174-dc47a859435c},0')) {
        $e = [RegFx45]::Delete($sub, $name)
        "step B: delete $name -> error $e"
    }
}
$k.Close(); $hb.Close()

"restarting Audiosrv..."
Stop-Service Audiosrv -Force
Start-Sleep -Seconds 1
Start-Service Audiosrv
Start-Sleep -Seconds 3
"Audiosrv: $((Get-Service Audiosrv).Status)"
