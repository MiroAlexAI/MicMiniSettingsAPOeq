# Read-only: ACLs of audio endpoint registry keys (via .NET, Get-Acl does not resolve these paths here)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$base = 'SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio'
$hb = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
$targets = [ordered]@{
    'mic (new)          Capture'   = "$base\Capture\{B69780FA-B021-4D10-9D3B-F37421741C95}"
    'mic (new)          FxProps'   = "$base\Capture\{B69780FA-B021-4D10-9D3B-F37421741C95}\FxProperties"
    'ZINGYOU (had APO)  Capture'   = "$base\Capture\{0370D9CC-E6AD-4B9D-87D7-F4B74EF60BAD}"
    'ZINGYOU            FxProps'   = "$base\Capture\{0370D9CC-E6AD-4B9D-87D7-F4B74EF60BAD}\FxProperties"
    'SoundBlaster (APO) Render'    = "$base\Render\{5590EFF0-89E3-4E05-93A7-F1CAA23273CA}"
    'SoundBlaster       FxProps'   = "$base\Render\{5590EFF0-89E3-4E05-93A7-F1CAA23273CA}\FxProperties"
    'branch root        Audio'     = $base
    'branch             Capture'   = "$base\Capture"
}
foreach ($t in $targets.Keys) {
    $k = $hb.OpenSubKey($targets[$t], [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadSubTree, [System.Security.AccessControl.RegistryRights]::ReadPermissions)
    if (-not $k) { "{0}: (cannot open)" -f $t; continue }
    $acl = $k.GetAccessControl()
    $k.Close()
    "{0}`n   owner: {1}   inheritance protected: {2}" -f $t, $acl.Owner, $acl.AreAccessRulesProtected
    foreach ($r in $acl.Access) { '   {0,-42} {1,-6} inherited={2,-5} {3}' -f $r.IdentityReference, $r.AccessControlType, $r.IsInherited, $r.RegistryRights }
}
$hb.Close()
