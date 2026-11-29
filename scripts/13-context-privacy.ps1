# Read-only: process context (package identity / elevation) and microphone privacy settings
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$src = @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class Ctx
{
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern int GetPackageFullName(IntPtr hProcess, ref uint len, StringBuilder name);
    [DllImport("userenv.dll", SetLastError = true)]
    static extern bool IsAppContainer(IntPtr token);   // userenv: IsAppContainer(HANDLE hToken)?? declared in userenv as BOOL IsAppContainer(HANDLE TokenHandle)
    [DllImport("advapi32.dll", SetLastError = true)]
    static extern bool OpenProcessToken(IntPtr h, uint access, out IntPtr token);
    [DllImport("advapi32.dll", SetLastError = true)]
    static extern bool GetTokenInformation(IntPtr token, int cls, out int info, int len, out int ret);
    [DllImport("advapi32.dll", SetLastError = true)]
    static extern bool IsTokenRestricted(IntPtr token);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
    static extern bool GetTokenInformation(IntPtr token, int cls, IntPtr info, int len, out int ret);

    public static void Run()
    {
        IntPtr h = GetCurrentProcess();
        uint len = 0;
        int rc = GetPackageFullName(h, ref len, null);
        Console.WriteLine("GetPackageFullName rc=" + rc + (rc == 122 ? " (has package identity, len " + len + ")" : rc == 15700 ? " (APPMODEL_ERROR_NO_PACKAGE: no package identity)" : ""));
        if (rc == 122)
        {
            StringBuilder sb = new StringBuilder((int)len + 2); len = (uint)sb.Capacity;
            rc = GetPackageFullName(h, ref len, sb);
            Console.WriteLine("package full name: " + sb.ToString());
        }
        IntPtr tok;
        if (OpenProcessToken(h, 0x0008, out tok))
        {
            int elev, ret;
            GetTokenInformation(tok, 20, out elev, 4, out ret);          // TokenElevation
            Console.WriteLine("TokenElevation (elevated): " + elev);
            GetTokenInformation(tok, 18, out elev, 4, out ret);          // TokenElevationType: 1 default, 2 full, 3 limited
            Console.WriteLine("TokenElevationType: " + elev);
            // TokenIsAppContainer = 29
            GetTokenInformation(tok, 29, out elev, 4, out ret);
            Console.WriteLine("TokenIsAppContainer: " + elev);
        }
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp
[Ctx]::Run()

'--- process ancestry ---'
$pid0 = $PID
for ($i = 0; $i -lt 8 -and $pid0; $i++) {
    $p = Get-CimInstance Win32_Process -Filter "ProcessId=$pid0" -ErrorAction SilentlyContinue
    if (-not $p) { break }
    '{0,-7} {1,-28} parent={2}' -f $p.ProcessId, $p.Name, $p.ParentProcessId
    $pid0 = $p.ParentProcessId
}

'--- raw svchost microphone entry + services hosted by svchost ---'
foreach ($root in 'HKLM:', 'HKCU:') {
    $e = "$root\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone\NonPackaged\C:#Windows#System32#svchost.exe"
    if (Test-Path -LiteralPath $e) {
        $k = Get-Item -LiteralPath $e
        "$e"
        foreach ($v in $k.GetValueNames()) {
            $val = $k.GetValue($v)
            $extra = ''
            if ($v -like 'LastUsedTime*') {
                if ($val -eq 0) { $extra = ' (0 = still in use)' } else { $extra = ' = ' + [DateTime]::FromFileTime($val).ToString('yyyy-MM-dd HH:mm:ss') }
            }
            '   {0} = {1}{2}' -f $v, $val, $extra
        }
    }
}
'--- microphone privacy (ConsentStore) ---'
foreach ($root in 'HKLM:', 'HKCU:') {
    $k = "$root\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone"
    if (Test-Path -LiteralPath $k) {
        $i = Get-Item -LiteralPath $k
        "$k  -> Value = $($i.GetValue('Value'))"
        $np = Get-Item -LiteralPath "$k\NonPackaged" -ErrorAction SilentlyContinue
        if ($np) { "   NonPackaged (desktop apps) = $($np.GetValue('Value'))" }
        # apps that currently use or recently used the microphone
        Get-ChildItem "$k\NonPackaged" -ErrorAction SilentlyContinue | ForEach-Object {
            $v = Get-ItemProperty -LiteralPath $_.PSPath
            $stop = if ($v.LastUsedTimeStop) { [DateTime]::FromFileTime($v.LastUsedTimeStop) } else { $null }
            $start = if ($v.LastUsedTimeStart) { [DateTime]::FromFileTime($v.LastUsedTimeStart) } else { $null }
            if ($stop -eq [DateTime]::FromFileTime(0)) { "   IN USE NOW : $($_.PSChildName)" }
            elseif ($start -gt (Get-Date).AddDays(-2)) { "   recent: $($_.PSChildName)  start=$start stop=$stop" }
        } | Select-Object -First 25
    } else { "$k (missing)" }
}
