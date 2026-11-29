# QUICK RAW LEVEL: capture the endpoint as-is (no config edits at all) for a few seconds and report
# whether real samples arrive. Diagnostic for "digital silence from the device itself".
param(
    [string]$EndpointId = '{0.0.1.00000000}.{b69780fa-b021-4d10-9d3b-f37421741c95}',
    [int]$Seconds = 5
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$src = @'
using System;
using System.Runtime.InteropServices;
using System.Threading;

public static class QuickLevel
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

    public static void Run(string endpointId, int seconds)
    {
        IMMDeviceEnumerator en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
        IntPtr dp;
        int hr = en.GetDevice(endpointId, out dp);
        if (hr != 0) { Console.WriteLine("GetDevice failed 0x" + hr.ToString("x8")); return; }
        IMMDevice dev = (IMMDevice)Marshal.GetObjectForIUnknown(dp);
        Guid ic = new Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2"), ica = new Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317"), empty = Guid.Empty;
        object oc;
        dev.Activate(ref ic, 0x17, IntPtr.Zero, out oc);
        IAudioClient client = (IAudioClient)oc;
        IntPtr fmt; client.GetMixFormat(out fmt);
        int ch = Marshal.ReadInt16(fmt, 2); int rate = Marshal.ReadInt32(fmt, 4); int bits = Marshal.ReadInt16(fmt, 14);
        client.Initialize(0, 0, 10000000, 0, fmt, ref empty);
        object occ; client.GetService(ref ica, out occ);
        IAudioCaptureClient cc = (IAudioCaptureClient)occ;
        client.Start();
        long sum = 0; long n = 0; double peak = 0; int nonzeroSamples = 0;
        DateTime until = DateTime.UtcNow.AddSeconds(seconds);
        while (DateTime.UtcNow < until)
        {
            Thread.Sleep(50);
            IntPtr data; uint frames, flags; long p, q; int gr;
            while ((gr = cc.GetBuffer(out data, out frames, out flags, out p, out q)) == 0)
            {
                int count = (int)(frames * ch);
                if (data != IntPtr.Zero)
                {
                    for (int i = 0; i < count; i++)
                    {
                        float v = (float)Marshal.PtrToStructure(new IntPtr(data.ToInt64() + i * 4), typeof(float));
                        double a = v < 0 ? -v : v;
                        sum += (long)(a * 1e9); n++;
                        if (a > peak) peak = a;
                        if (a > 1e-7f) nonzeroSamples++;
                    }
                }
                cc.ReleaseBuffer(frames);
            }
            if (gr != 0 && gr != unchecked((int)0x08890001)) { Console.WriteLine("GetBuffer failed 0x" + gr.ToString("x8")); client.Stop(); return; }
        }
        client.Stop();
        double rms = n > 0 ? Math.Sqrt((sum / 1e18) / n) : 0;
        Console.WriteLine("format: " + ch + " ch " + rate + " Hz " + bits + "-bit float, samples=" + n);
        Console.WriteLine("rms=" + (rms > 1e-9 ? (20 * Math.Log10(rms)).ToString("0.0") : "-inf") + " dBFS, peak=" + (peak > 1e-9 ? (20 * Math.Log10(peak)).ToString("0.0") : "-inf") + " dBFS");
        Console.WriteLine(n == 0 ? "NO SAMPLES AT ALL" : (nonzeroSamples == 0 ? "ALL SAMPLES ARE EXACTLY ZERO -> the device itself delivers digital silence" : "real samples: " + nonzeroSamples + "/" + n + " non-zero"));
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp
[QuickLevel]::Run($EndpointId, $Seconds)
