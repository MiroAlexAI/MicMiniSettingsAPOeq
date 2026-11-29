# LIVE PROOF per endpoint: play a quiet tone on the speakers and capture it through each mic's
# processing chain; then temporarily set Preamp -20 dB in that device's chain file and measure again.
# A drop of ~20 dB proves Equalizer APO processing is really active on this endpoint (the same stream
# that browsers and other apps record). Chain files are restored byte-for-byte.
param(
    [string]$SpeakerId = '{0.0.0.00000000}.{ac1042f6-d981-4b23-ae3e-ad4b9e419690}',
    [string]$Only
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$utf8 = New-Object Text.UTF8Encoding $false
$devices = @(
    @{ name = 'ZINGYOU';  id = '{0.0.1.00000000}.{0370d9cc-e6ad-4b9d-87d7-f4b74ef60bad}'; chain = 'C:\Program Files\EqualizerAPO\config\chain-0370d9cce6ad.txt' },
    @{ name = 'Realtek';  id = '{0.0.1.00000000}.{7d895b34-0fc5-45c5-996d-781e578b11f0}'; chain = 'C:\Program Files\EqualizerAPO\config\chain-7d895b340fc5.txt' },
    @{ name = 'micMini';  id = '{0.0.1.00000000}.{b69780fa-b021-4d10-9d3b-f37421741c95}'; chain = 'C:\Program Files\EqualizerAPO\config\micMini.txt' }
)
if ($Only) { $devices = @($devices | Where-Object { $_.name -like ('*' + $Only + '*') }) }

$src = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Runtime.InteropServices;
using System.Threading;

namespace VerifyAll
{
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    public class MMDeviceEnumeratorCom { }

    [StructLayout(LayoutKind.Sequential)]
    public struct WAVEFORMATEX { public ushort wFormatTag, nChannels; public uint nSamplesPerSec, nAvgBytesPerSec; public ushort nBlockAlign, wBitsPerSample, cbSize; }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDeviceEnumerator
    {
        [PreserveSig] int EnumAudioEndpoints(int f, uint m, out IntPtr d);
        [PreserveSig] int GetDefaultAudioEndpoint(int f, int r, out IntPtr e);
        [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IMMDevice device);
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

    [ComImport, Guid("F294ACFC-3146-4483-A7BF-ADDCA7C260E2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IAudioRenderClient
    {
        [PreserveSig] int GetBuffer(uint frames, out IntPtr data);
        [PreserveSig] int ReleaseBuffer(uint frames, uint flags);
    }

    public static class Program
    {
        static Guid IID_Vol = new Guid("5CDF2C82-841E-4546-9722-0CF74078229A");
        static Guid IID_Client = new Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2");
        static Guid IID_Cap = new Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317");
        static Guid IID_Ren = new Guid("F294ACFC-3146-4483-A7BF-ADDCA7C260E2");
        static Guid Empty = Guid.Empty;
        static IAudioClient rc, mc; static IAudioRenderClient rr; static IAudioCaptureClient cc;
        static uint rbuf, rch, rrate; static long toneFrames; static bool toneOn;

        static void Pump(int ms, out double rms, out double peak)
        {
            double sum = 0; long n = 0; peak = 0;
            DateTime until = DateTime.UtcNow.AddMilliseconds(ms);
            while (DateTime.UtcNow < until)
            {
                uint pad; rc.GetCurrentPadding(out pad);
                uint space = rbuf - pad;
                if (space > rbuf / 2)
                {
                    IntPtr p; rr.GetBuffer(space, out p);
                    for (uint f = 0; f < space; f++)
                    {
                        float s = 0;
                        if (toneOn)
                        {
                            double t = toneFrames / (double)rrate;
                            double fade = Math.Min(1.0, t / 0.05);
                            s = (float)(0.05 * fade * (Math.Sin(2 * Math.PI * 523.25 * t) + Math.Sin(2 * Math.PI * 783.99 * t)));
                            toneFrames++;
                        }
                        for (int c = 0; c < rch; c++) Marshal.StructureToPtr(s, new IntPtr(p.ToInt64() + ((f * rch + c) * 4)), false);
                    }
                    rr.ReleaseBuffer(space, 0);
                }
                IntPtr data; uint frames, flags; long pos, qpc; int gr;
                while ((gr = cc.GetBuffer(out data, out frames, out flags, out pos, out qpc)) == 0)
                {
                    int count = (int)frames * Marshal.ReadInt16(fmtMic, 2);
                    for (int i = 0; i < count && data != IntPtr.Zero; i++)
                    {
                        float v = (float)Marshal.PtrToStructure(new IntPtr(data.ToInt64() + i * 4), typeof(float));
                        double a = v < 0 ? -v : v;
                        sum += v * (double)v; n++;
                        if (a > peak) peak = a;
                    }
                    cc.ReleaseBuffer(frames);
                }
                if (gr != 0 && gr != unchecked((int)0x08890001)) throw new Exception("GetBuffer 0x" + gr.ToString("x8"));
                Thread.Sleep(15);
            }
            rms = n > 0 ? Math.Sqrt(sum / n) : 0;
        }

        static IntPtr fmtMic;

        static string Db(double x) { return x > 1e-9 ? (20 * Math.Log10(x)).ToString("0.0") : "-inf"; }

        static string Measure(bool tone, int drainMs)
        {
            toneOn = false; toneFrames = 0; double r, p;
            if (drainMs > 0) Pump(drainMs, out r, out p);
            if (tone) { toneOn = true; Pump(600, out r, out p); }
            Pump(2200, out r, out p);
            toneOn = false;
            return Db(r) + " / peak " + Db(p);
        }

        public static string Run(string micId, string micConfig)
        {
            IMMDeviceEnumerator en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
            IMMDevice mic, spk;
            if (en.GetDevice(micId, out mic) != 0) return "mic not found";
            if (en.GetDevice("{0.0.0.00000000}.{ac1042f6-d981-4b23-ae3e-ad4b9e419690}", out spk) != 0) return "speakers not found";
            Guid g = IID_Vol; object om;
            if (mic.Activate(ref g, 0x17, IntPtr.Zero, out om) != 0) return "mic volume failed";
            IAudioEndpointVolume mv = (IAudioEndpointVolume)om;
            float orig; bool mute;
            mv.GetMasterVolumeLevel(out orig); mv.GetMute(out mute);

            byte[] raw = File.ReadAllBytes(micConfig);
            string original = Encoding.UTF8.GetString(raw);
            try
            {
                object or, oc;
                g = IID_Client;
                if (spk.Activate(ref g, 0x17, IntPtr.Zero, out or) != 0) return "speaker client failed";
                rc = (IAudioClient)or;
                IntPtr rfmt; rc.GetMixFormat(out rfmt);
                WAVEFORMATEX rw = (WAVEFORMATEX)Marshal.PtrToStructure(rfmt, typeof(WAVEFORMATEX));
                rch = rw.nChannels; rrate = rw.nSamplesPerSec;
                if (rc.Initialize(0, 0, 2000000, 0, rfmt, ref Empty) != 0) return "speaker init failed";
                rc.GetBufferSize(out rbuf);
                object orr; if (rc.GetService(ref IID_Ren, out orr) != 0) return "speaker render failed";
                rr = (IAudioRenderClient)orr;

                g = IID_Client;
                if (mic.Activate(ref g, 0x17, IntPtr.Zero, out oc) != 0) return "mic client failed";
                mc = (IAudioClient)oc;
                mc.GetMixFormat(out fmtMic);
                if (mc.Initialize(0, 0, 1000000, 0, fmtMic, ref Empty) != 0) return "mic init failed";
                object occ; if (mc.GetService(ref IID_Cap, out occ) != 0) return "mic capture failed";
                cc = (IAudioCaptureClient)occ;
                mv.SetMute(false, ref Empty);
                rc.Start(); mc.Start();

                string floor = Measure(false, 0);
                string b = Measure(true, 300);

                string edited = System.Text.RegularExpressions.Regex.Replace(original, @"(?m)^Preamp:\s*[+-]?[0-9.,]+\s*dB", "Preamp: -20 dB");
                if (edited == original) return "no Preamp line in " + micConfig;
                File.WriteAllText(micConfig, edited, new UTF8Encoding(false));
                double r, p; Pump(3000, out r, out p);       // APO hot-reload
                string c = Measure(true, 300);

                File.WriteAllBytes(micConfig, raw);
                Pump(3000, out r, out p);
                string d = Measure(true, 300);
                double bd, cd, dd;
                double.TryParse(b.Split(' ')[0], out bd);
                double.TryParse(c.Split(' ')[0], out cd);
                double.TryParse(d.Split(' ')[0], out dd);
                string verdict = (bd - cd) > 15 ? "PROCESSING IS LIVE on this endpoint" : "NO LIVE EFFECT - processing does not reach this stream!";
                return string.Format("floor {0} | tone {1} | tone@Preamp-20 {2} | restored {3}  =>  B-C = {4:0.0} dB: {5}",
                    floor, b, c, d, bd - cd, verdict);
            }
            finally
            {
                File.WriteAllBytes(micConfig, raw);
                try { mc.Stop(); rc.Stop(); } catch (Exception) { }
                mv.SetMute(mute, ref Empty);
                mv.SetMasterVolumeLevel(orig, ref Empty);
            }
        }
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp

foreach ($d in $devices) {
    "=== " + $d.name + " ==="
    [VerifyAll.Program]::Run($d.id, $d.chain)
    ""
}
"chain files restored byte-for-byte."
