# Attach Equalizer APO to the mini mic capture endpoint and scope the configuration to it.
# Idempotent: safe to run again. Rollback: 21-uninstall-eqapo-mic.ps1
param(
    [string]$EndpointGuid = '{B69780FA-B021-4D10-9D3B-F37421741C95}',
    [string]$DeviceInstanceId = 'USB\VID_8087&PID_1024\LTJPXDJ9LD',
    [string]$Templates = (Join-Path (Split-Path -Parent $PSScriptRoot) 'eqapo'),
    [string]$Ap = 'C:\Program Files\EqualizerAPO\config'
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

$fx = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture\$EndpointGuid\FxProperties"
$apoKey = '{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},1'     # PKEY_FX_PostMixEffectClsid
$apoClsid = '{EACD2258-FCAC-4FF4-B36D-419E924A6D79}'   # EqualizerAPO.dll (registered on this machine)
$sysFxKey = '{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5'  # PKEY_AudioEndpoint_Disable_SysFx

# 1) configuration files (UTF-8 without BOM, CRLF - same format the Equalizer APO editor writes)
$utf8 = New-Object Text.UTF8Encoding $false
$stamp = Get-Date -Format 'yyyy-MM-dd_HHmmss'
# keep the very first backup of config.txt (made before this script ever touched it)
if (-not (Get-ChildItem -LiteralPath $Ap -Filter 'config.txt.bak-*')) {
    if (Test-Path -LiteralPath (Join-Path $Ap 'config.txt')) {
        Copy-Item -LiteralPath (Join-Path $Ap 'config.txt') -Destination (Join-Path $Ap "config.txt.bak-$stamp")
        "backup: config.txt.bak-$stamp"
    }
} else { 'config.txt backup already exists, keeping the original one' }
foreach ($name in 'config.txt', 'micMini.txt') {
    $text = [IO.File]::ReadAllText((Join-Path $Templates $name), [Text.Encoding]::UTF8)
    $text = ($text -replace "`r?`n", "`r`n")
    [IO.File]::WriteAllText((Join-Path $Ap $name), $text, $utf8)
    "written: $(Join-Path $Ap $name)"
}

# 2) attach the APO to the endpoint (same registration the Configurator made for the previous mic).
#    MMDevices keys grant Administrators only KEY_SET_VALUE - not enough for New-ItemProperty or .NET SetValue,
#    but enough for a raw RegSetValueEx (the same way the Configurator writes).
$regSrc = @'
using System;
using System.Runtime.InteropServices;

public static class RegFx
{
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
    static extern int RegOpenKeyEx(IntPtr hKey, string sub, int options, int sam, out IntPtr result);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
    static extern int RegSetValueEx(IntPtr hKey, string valueName, int reserved, int type, byte[] data, int size);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
    static extern int RegQueryValueEx(IntPtr hKey, string valueName, IntPtr reserved, out int type, byte[] data, ref int size);
    [DllImport("advapi32.dll")]
    static extern int RegCloseKey(IntPtr hKey);
    static IntPtr HKLM = new IntPtr(unchecked((int)0x80000002));

    public static int SetString(string sub, string name, string value)
    {
        IntPtr h;
        int err = RegOpenKeyEx(HKLM, sub, 0, 0x0002, out h);          // KEY_SET_VALUE
        if (err != 0) return err;
        byte[] data = System.Text.Encoding.Unicode.GetBytes(value + "\0");
        err = RegSetValueEx(h, name, 0, 1, data, data.Length);        // REG_SZ
        RegCloseKey(h);
        return err;
    }

    public static int SetDword(string sub, string name, int value)
    {
        IntPtr h;
        int err = RegOpenKeyEx(HKLM, sub, 0, 0x0002, out h);
        if (err != 0) return err;
        byte[] data = BitConverter.GetBytes(value);
        err = RegSetValueEx(h, name, 0, 4, data, data.Length);        // REG_DWORD
        RegCloseKey(h);
        return err;
    }

    public static string[] List(string sub)
    {
        IntPtr h;
        int err = RegOpenKeyEx(HKLM, sub, 0, 0x20019, out h);         // KEY_READ
        if (err != 0) return new string[] { "(cannot open, error " + err + ")" };
        System.Collections.Generic.List<string> lines = new System.Collections.Generic.List<string>();
        IntPtr key = new IntPtr(unchecked((int)0x80000002));
        // enumerate value names via .NET for simplicity (read access is not restricted)
        RegCloseKey(h);
        return lines.ToArray();
    }
}
'@
Add-Type -TypeDefinition $regSrc -Language CSharp
$sub = "SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture\$EndpointGuid\FxProperties"
$e1 = [RegFx]::SetString($sub, $apoKey, $apoClsid)
$e2 = [RegFx]::SetDword($sub, $sysFxKey, 0)
if ($e1 -ne 0 -or $e2 -ne 0) { throw "registry write failed: APO CLSID error $e1, Disable_SysFx error $e2" }
'FxProperties now:'
$k = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
$fk = $k.OpenSubKey($sub)
foreach ($v in $fk.GetValueNames()) { '   {0} = {1}' -f $v, $fk.GetValue($v) }
$fk.Close(); $k.Close()

# 3) restart the Windows Audio service so the audio engine picks up the new effect registration.
#    Restarting the receiver as a device is refused while the audio service holds it open; this takes about
#    3 seconds and briefly interrupts playback. A reboot works as well.
Stop-Service Audiosrv -Force
Start-Sleep -Seconds 1
Start-Service Audiosrv
Start-Sleep -Seconds 3
"Windows Audio service: $((Get-Service Audiosrv).Status)"
