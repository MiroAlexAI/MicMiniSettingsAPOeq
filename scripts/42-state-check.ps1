# Read-only diagnostics: which device the app currently edits, APO registration per endpoint,
# and whether each mic actually delivers samples right now (TX/mute state).
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$settings = "$env:LOCALAPPDATA\MicMiniSettings\settings.txt"
'--- app selection ---'
if (Test-Path -LiteralPath $settings) { Get-Content $settings } else { '(settings.txt not found)' }

'--- APO registration per capture endpoint ---'
$fxBase = 'SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture'
$hb = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
foreach ($guid in 'B69780FA-B021-4D10-9D3B-F37421741C95', '0370D9CC-E6AD-4B9D-87D7-F4B74EF60BAD', '7D895B34-0FC5-45C5-996D-781E578B11F0') {
    $fx = $hb.OpenSubKey("$fxBase\{$guid}\FxProperties")
    $v = if ($fx) { $fx.GetValue('{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},1') } else { '(no FxProperties key)' }
    $dis = if ($fx) { $fx.GetValue('{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5') } else { '' }
    '{0}  APO={1}  Disable_SysFx={2}' -f $guid.Substring(0, 8), $v, $dis
}
$hb.Close()

'--- config.txt sections mentioning devices ---'
Get-Content 'C:\Program Files\EqualizerAPO\config\config.txt' | Where-Object { $_ -match '^\s*(Device|Include):' }

'--- live sample check per mic (3 s each, no config changes) ---'
$src = @'
using System;
using System.Runtime.InteropServices;
using System.Threading;

public static class Level3
{
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    public class MMDeviceEnumeratorCom { }
    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDeviceEnumerator
    {
        [PreserveSig] int EnumAudioEndpoints(int f, uint m, out IntPtr d);
        [PreserveSig] int GetDefaultAudioEndpoint(int f, int r, out IntPtr e);
        [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IntPtr device);
        [PreserveSig] int RegisterEndpointNotificationCallback(IntPtr c);
        [PreserveSig] int UnregisterEndpointNotificationCallback(IntPtr c);
    }
    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDevice
    {
        [PreserveSig] int Activate(ref Guid iid, uint clsCtx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o);
        [PreserveSig] int OpenPropertyStore(uint a, out IntPtr s);
        [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
        [PreserveSig] int GetState(out uint state);
    }
    [ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IAudioEndpointVolume
    {
        [PreserveSig] int RegisterControlChangeNotify(IntPtr n);
        [PreserveSig] int UnregisterControlChangeNotify(IntPtr n);
        [PreserveSig] int GetChannelCount(out uint c);
        [PreserveSig] int SetMasterVolumeLevel(float l, ref Guid ctx);
        [PreserveSig] int SetMasterVolumeLevelScalar(float l, ref Guid ctx);
        [PreserveSig] int GetMasterVolumeLevel(out float l);
        [PreserveSig] int GetMasterVolumeLevelScalar(out float l);
        [PreserveSig] int SetChannelVolumeLevel(uint c, float l, ref Guid ctx);
        [PreserveSig] int SetChannelVolumeLevelScalar(uint c, float l, ref Guid ctx);
        [PreserveSig] int GetChannelVolumeLevel(uint c, out float l);
        [PreserveSig] int GetChannelVolumeLevelScalar(uint c, out float l);
        [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool m, ref Guid ctx);
        [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool m);
        [PreserveSig] int GetVolumeStepInfo(out uint s, out uint sc);
        [PreserveSig] int VolumeStepUp(ref Guid ctx);
        [PreserveSig] int VolumeStepDown(ref Guid ctx);
        [PreserveSig] int QueryHardwareSupport(out uint mask);
        [PreserveSig] int GetVolumeRange(out float min, out float max, out float inc);
    }
    [ComImport, Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IAudioClient
    {
        [PreserveSig] int Initialize(int s, int f, long b, long p, IntPtr fmt, ref Guid g);
        [PreserveSig] int GetBufferSize(out uint sz);
        [PreserveSig] int GetStreamLatency(out long l);
        [PreserveSig] int GetCurrentPadding(out uint p);
        [PreserveSig] int IsFormatSupported(int s, IntPtr f, out IntPtr c);
        [PreserveSig] int GetMixFormat(out IntPtr f);
        [PreserveSig] int GetDevicePeriod(out long d, long m);
        [PreserveSig] int Start();
        [PreserveSig] int Stop();
        [PreserveSig] int Reset();
        [PreserveSig] int SetEventHandle(IntPtr h);
        [PreserveSig] int GetService(ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object o);
    }
    [ComImport, Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IAudioCaptureClient
    {
        [PreserveSig] int GetBuffer(out IntPtr d, out uint f, out uint fl, out long p, out long q);
        [PreserveSig] int ReleaseBuffer(uint f);
        [PreserveSig] int GetNextPacketSize(out uint f);
    }

    public static string Check(string endpointId)
    {
        IMMDeviceEnumerator en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
        IntPtr dp;
        int hr = en.GetDevice(endpointId, out dp);
        if (hr != 0) return "endpoint not found (0x" + hr.ToString("x8") + ")";
        IMMDevice dev = (IMMDevice)Marshal.GetObjectForIUnknown(dp);
        Guid iv = new Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), ic = new Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2"), ica = new Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317"), e = Guid.Empty;
        object ov;
        string muteInfo = "";
        if (dev.Activate(ref iv, 0x17, IntPtr.Zero, out ov) == 0 && ov != null)
        {
            bool m;
            if (((IAudioEndpointVolume)ov).GetMute(out m) == 0) muteInfo = ", PC-mute=" + (m ? "ON" : "off");
        }
        object oc;
        if (dev.Activate(ref ic, 0x17, IntPtr.Zero, out oc) != 0) return "Activate failed" + muteInfo;
        IAudioClient client = (IAudioClient)oc;
        IntPtr fmt; client.GetMixFormat(out fmt);
        if (client.Initialize(0, 0, 10000000, 0, fmt, ref e) != 0) return "Initialize failed" + muteInfo;
        object occ;
        if (client.GetService(ref ica, out occ) != 0) return "GetService failed" + muteInfo;
        IAudioCaptureClient cc = (IAudioCaptureClient)occ;
        client.Start();
        long nonzero = 0, total = 0; double peak = 0, sum = 0;
        DateTime until = DateTime.UtcNow.AddSeconds(3);
        while (DateTime.UtcNow < until)
        {
            Thread.Sleep(30);
            IntPtr data; uint frames, flags; long p, q; int gr;
            while ((gr = cc.GetBuffer(out data, out frames, out flags, out p, out q)) == 0)
            {
                int count = (int)frames * Marshal.ReadInt16(fmt, 2);
                for (int i = 0; i < count && data != IntPtr.Zero; i++)
                {
                    float v = (float)Marshal.PtrToStructure(new IntPtr(data.ToInt64() + i * 4), typeof(float));
                    double a = v < 0 ? -v : v;
                    if (a > 1e-7) nonzero++;
                    if (a > peak) peak = a;
                    sum += v * (double)v; total++;
                }
                cc.ReleaseBuffer(frames);
            }
            if (gr != 0 && gr != unchecked((int)0x08890001)) { client.Stop(); return "GetBuffer failed" + muteInfo; }
        }
        client.Stop();
        double rms = total > 0 ? Math.Sqrt(sum / total) : 0;
        string verdict = total == 0 ? "no samples" : nonzero == 0 ? "DIGITAL SILENCE (TX muted/off or hardware muted)" : "samples OK, rms=" + (rms > 1e-9 ? (20 * Math.Log10(rms)).ToString("0.0") : "-inf") + " dBFS, peak=" + (peak > 1e-9 ? (20 * Math.Log10(peak)).ToString("0.0") : "-inf");
        return verdict + muteInfo;
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp
'  ZINGYOU:  ' + [Level3]::Check('{0.0.1.00000000}.{0370d9cc-e6ad-4b9d-87d7-f4b74ef60bad}')
'  Realtek:  ' + [Level3]::Check('{0.0.1.00000000}.{7d895b34-0fc5-45c5-996d-781e578b11f0}')
'  micMini:  ' + [Level3]::Check('{0.0.1.00000000}.{b69780fa-b021-4d10-9d3b-f37421741c95}')
