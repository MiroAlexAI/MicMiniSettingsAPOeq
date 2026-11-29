# Rollback of 20-install-eqapo-mic.ps1: detach Equalizer APO from the mic and restore the previous config.txt
param(
    [string]$EndpointGuid = '{B69780FA-B021-4D10-9D3B-F37421741C95}',
    [string]$DeviceInstanceId = 'USB\VID_8087&PID_1024\LTJPXDJ9LD',
    [string]$Ap = 'C:\Program Files\EqualizerAPO\config'
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

$sub = "SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture\$EndpointGuid\FxProperties"
$regSrc = @'
using System;
using System.Runtime.InteropServices;

public static class RegFxUndo
{
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
    static extern int RegOpenKeyEx(IntPtr hKey, string sub, int options, int sam, out IntPtr result);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
    static extern int RegDeleteValue(IntPtr hKey, string valueName);
    [DllImport("advapi32.dll")]
    static extern int RegCloseKey(IntPtr hKey);
    static IntPtr HKLM = new IntPtr(unchecked((int)0x80000002));

    // 0 = deleted, 2 = value not present, anything else = error
    public static int Delete(string sub, string name)
    {
        IntPtr h;
        int err = RegOpenKeyEx(HKLM, sub, 0, 0x0002, out h);          // KEY_SET_VALUE is enough to delete values
        if (err != 0) return err;
        err = RegDeleteValue(h, name);
        RegCloseKey(h);
        return err;
    }
}
'@
Add-Type -TypeDefinition $regSrc -Language CSharp
foreach ($name in '{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},1', '{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5') {
    $r = [RegFxUndo]::Delete($sub, $name)
    if ($r -eq 0) { "removed: $name" } elseif ($r -eq 2) { "not present: $name" } else { "delete failed (error $r): $name" }
}
$k = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
$fk = $k.OpenSubKey($sub)
if ($fk) { 'FxProperties now:'; foreach ($v in $fk.GetValueNames()) { '   {0} = {1}' -f $v, $fk.GetValue($v) }; $fk.Close() }
$k.Close()

$backup = Get-ChildItem -LiteralPath $Ap -Filter 'config.txt.bak-*' | Sort-Object Name | Select-Object -Last 1
if ($backup) {
    Copy-Item -LiteralPath $backup.FullName -Destination (Join-Path $Ap 'config.txt') -Force
    "config.txt restored from $($backup.Name)"
} else { 'no config.txt backup found - config.txt left as is' }
foreach ($f in Get-ChildItem -LiteralPath $Ap -Filter 'micMini.txt*') { Remove-Item -LiteralPath $f.FullName; "deleted: $($f.Name)" }

Stop-Service Audiosrv -Force
Start-Sleep -Seconds 1
Start-Service Audiosrv
Start-Sleep -Seconds 3
"Windows Audio service: $((Get-Service Audiosrv).Status)"
