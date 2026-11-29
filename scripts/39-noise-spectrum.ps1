# NOISE SPECTRUM of several capture endpoints: octave-band levels of the room noise captured raw.
# For endpoints managed by the app the gate/low-cut lines of their chain file are temporarily commented out
# (the file bytes are restored right after that device's measurement). Realtek has no chain file and is
# measured as-is. Nothing is played; audio stays in memory.
param(
    [int]$Seconds = 10,
    [string]$Only
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$utf8 = New-Object Text.UTF8Encoding $false

$devices = @(
    @{ name = 'ZINGYOU ZY-UA2';  id = '{0.0.1.00000000}.{0370d9cc-e6ad-4b9d-87d7-f4b74ef60bad}'; chain = 'C:\Program Files\EqualizerAPO\config\chain-0370d9cce6ad.txt' },
    @{ name = 'Realtek array';   id = '{0.0.1.00000000}.{7d895b34-0fc5-45c5-996d-781e578b11f0}'; chain = '' },
    @{ name = 'МикрофонМИНИ (для сравнения)'; id = '{0.0.1.00000000}.{b69780fa-b021-4d10-9d3b-f37421741c95}'; chain = 'C:\Program Files\EqualizerAPO\config\micMini.txt' }
)
if ($Only) { $devices = @($devices | Where-Object { $_.id -like ('*' + $Only + '*') }) }

$src = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

namespace NoiseSpectrum
{
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    public class MMDeviceEnumeratorCom { }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDeviceEnumerator
    {
        [PreserveSig] int EnumAudioEndpoints(int flow, uint mask, out IntPtr devices);
        [PreserveSig] int GetDefaultAudioEndpoint(int flow, int role, out IntPtr endpoint);
        [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IntPtr device);
        [PreserveSig] int RegisterEndpointNotificationCallback(IntPtr c);
        [PreserveSig] int UnregisterEndpointNotificationCallback(IntPtr c);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDevice
    {
        [PreserveSig] int Activate(ref Guid iid, uint clsCtx, IntPtr param, [MarshalAs(UnmanagedType.IUnknown)] out object iface);
        [PreserveSig] int OpenPropertyStore(uint access, out IntPtr store);
        [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
        [PreserveSig] int GetState(out uint state);
    }

    [ComImport, Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IAudioClient
    {
        [PreserveSig] int Initialize(int shareMode, int streamFlags, long bufferDuration, long periodicity, IntPtr format, ref Guid sessionGuid);
        [PreserveSig] int GetBufferSize(out uint size);
        [PreserveSig] int GetStreamLatency(out long latency);
        [PreserveSig] int GetCurrentPadding(out uint padding);
        [PreserveSig] int IsFormatSupported(int shareMode, IntPtr format, out IntPtr closest);
        [PreserveSig] int GetMixFormat(out IntPtr format);
        [PreserveSig] int GetDevicePeriod(out long defaultPeriod, out long minimumPeriod);
        [PreserveSig] int Start();
        [PreserveSig] int Stop();
        [PreserveSig] int Reset();
        [PreserveSig] int SetEventHandle(IntPtr handle);
        [PreserveSig] int GetService(ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object service);
    }

    [ComImport, Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IAudioCaptureClient
    {
        [PreserveSig] int GetBuffer(out IntPtr data, out uint frames, out uint flags, out long devicePos, out long qpcPos);
        [PreserveSig] int ReleaseBuffer(uint frames);
        [PreserveSig] int GetNextPacketSize(out uint frames);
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
        [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, ref Guid ctx);
        [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool mute);
        [PreserveSig] int GetVolumeStepInfo(out uint s, out uint sc);
        [PreserveSig] int VolumeStepUp(ref Guid ctx);
        [PreserveSig] int VolumeStepDown(ref Guid ctx);
        [PreserveSig] int QueryHardwareSupport(out uint mask);
        [PreserveSig] int GetVolumeRange(out float min, out float max, out float inc);
    }

    public static class Program
    {
        const int Fft = 8192;
        static int rate = 48000;
        static float[] buf = new float[65536];

        static void ComputeFft(double[] re, double[] im)
        {
            int n = re.Length;
            for (int i = 1, j = 0; i < n; i++)
            {
                int bit = n >> 1;
                for (; (j & bit) != 0; bit >>= 1) j ^= bit;
                j ^= bit;
                if (i < j) { double t = re[i]; re[i] = re[j]; re[j] = t; t = im[i]; im[i] = im[j]; im[j] = t; }
            }
            for (int len = 2; len <= n; len <<= 1)
            {
                double ang = -2 * Math.PI / len;
                double wr = Math.Cos(ang), wi = Math.Sin(ang);
                for (int i = 0; i < n; i += len)
                {
                    double cr = 1, ci = 0;
                    for (int k = 0; k < len / 2; k++)
                    {
                        double ur = re[i + k], ui = im[i + k];
                        double vr = re[i + k + len / 2] * cr - im[i + k + len / 2] * ci;
                        double vi = re[i + k + len / 2] * ci + im[i + k + len / 2] * cr;
                        re[i + k] = ur + vr; im[i + k] = ui + vi;
                        re[i + k + len / 2] = ur - vr; im[i + k + len / 2] = ui - vi;
                        double ncr = cr * wr - ci * wi; ci = cr * wi + ci * wr; cr = ncr;
                    }
                }
            }
        }

        static string Db(double x) { return x > 1e-9 ? (20 * Math.Log10(x)).ToString("0.0") : "<-180"; }

        public static string[] Run(string endpointId, int seconds)
        {
            List<string> outp = new List<string>();
            IMMDeviceEnumerator en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
            IntPtr devPtr;
            int hr = en.GetDevice(endpointId, out devPtr);
            if (hr != 0) { return new string[] { "GetDevice failed 0x" + hr.ToString("x8") }; }
            IMMDevice dev = (IMMDevice)Marshal.GetObjectForIUnknown(devPtr);
            Guid iidClient = new Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2"), iidCap = new Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317"), empty = Guid.Empty;
            object oc;
            hr = dev.Activate(ref iidClient, 0x17, IntPtr.Zero, out oc);
            if (hr != 0) return new string[] { "Activate failed 0x" + hr.ToString("x8") };
            IAudioClient client = (IAudioClient)oc;
            IntPtr fmt;
            client.GetMixFormat(out fmt);
            int ch = Marshal.ReadInt16(fmt, 2);
            rate = Marshal.ReadInt32(fmt, 4);
            hr = client.Initialize(0, 0, 10000000, 0, fmt, ref empty);
            if (hr != 0) return new string[] { "Initialize failed 0x" + hr.ToString("x8") };
            object occ;
            hr = client.GetService(ref iidCap, out occ);
            if (hr != 0) return new string[] { "GetService failed 0x" + hr.ToString("x8") };
            IAudioCaptureClient cc = (IAudioCaptureClient)occ;

            // a muted device delivers digital silence: unmute for the measurement, restore afterwards
            bool wasMuted = false;
            Guid iidVol = new Guid("5CDF2C82-841E-4546-9722-0CF74078229A");
            object ov;
            if (dev.Activate(ref iidVol, 0x17, IntPtr.Zero, out ov) == 0 && ov != null)
            {
                IAudioEndpointVolume vol = (IAudioEndpointVolume)ov;
                bool m;
                if (vol.GetMute(out m) == 0 && m)
                {
                    Guid e = Guid.Empty;
                    if (vol.SetMute(false, ref e) == 0) { wasMuted = true; Console.WriteLine("  (микрофон был выключен (Mute) - включил на время замера)"); }
                }
            }

            client.Start();

            double[] specSum = new double[Fft / 2];
            long windows = 0;
            double[] re = new double[Fft], im = new double[Fft];
            double[] hann = new double[Fft];
            for (int i = 0; i < Fft; i++) hann[i] = 0.5 * (1 - Math.Cos(2 * Math.PI * i / (Fft - 1)));
            double carrySum = 0; long carried = 0;
            DateTime until = DateTime.UtcNow.AddSeconds(seconds);
            while (DateTime.UtcNow < until)
            {
                Thread.Sleep(40);
                IntPtr data; uint frames, flags; long pos, qpc; int gr;
                while ((gr = cc.GetBuffer(out data, out frames, out flags, out pos, out qpc)) == 0)
                {
                    int count = (int)frames * ch;
                    if (count > buf.Length) buf = new float[count];
                    if (count > 0 && data != IntPtr.Zero) Marshal.Copy(data, buf, 0, count);
                    cc.ReleaseBuffer(frames);
                    int idx = 0;
                    while (idx < count)
                    {
                        int take = Math.Min(count - idx, Fft - (int)carried);
                        for (int i = 0; i < take; i++)
                        {
                            double v = buf[idx + i];                       // channels are mixed as captured (frames*ch flat)
                            carrySum += v * v;
                            re[carried + i] = v * hann[carried + i];
                            im[carried + i] = 0;
                        }
                        carried += take; idx += take;
                        if (carried == Fft)
                        {
                            ComputeFft(re, im);
                            for (int k = 0; k < Fft / 2; k++) specSum[k] += re[k] * re[k] + im[k] * im[k];
                            windows++;
                            carrySum = 0; carried = 0;
                        }
                    }
                }
                if (gr != 0 && gr != unchecked((int)0x08890001)) { client.Stop(); if (wasMuted) { Guid e = Guid.Empty; ((IAudioEndpointVolume)ov).SetMute(true, ref e); } return new string[] { "GetBuffer failed 0x" + gr.ToString("x8") }; }
            }
            client.Stop();
            if (wasMuted) { Guid e = Guid.Empty; ((IAudioEndpointVolume)ov).SetMute(true, ref e); Console.WriteLine("  (Mute возвращён)"); }
            Marshal.ReleaseComObject(cc); Marshal.ReleaseComObject(client); Marshal.ReleaseComObject(dev); Marshal.ReleaseComObject(en);
            if (windows == 0) return new string[] { "no data captured" };

            double[] edges = { 20, 44.7, 89.4, 178, 356, 711, 1423, 2845, 5690, 11380, 20000 };
            double binHz = (double)rate / Fft;
            string[] names = { "31.5", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k" };
            double[] bands = new double[names.Length];
            double total = 0;
            for (int b = 0; b < names.Length; b++)
            {
                double sum = 0;
                int from = (int)(edges[b] / binHz), to = Math.Min((int)(edges[b + 1] / binHz), Fft / 2 - 1);
                if (from > to) { bands[b] = 0; continue; }
                for (int k = from; k <= to; k++) sum += specSum[k];
                bands[b] = Math.Sqrt(2 * sum / windows) / Fft / 0.6124;
                total += bands[b] * bands[b];
            }
            total = Math.Sqrt(total);
            // the capture mixes frames*ch samples flat, so stereo devices are louder by sqrt(ch): normalise
            if (ch > 1) { double k = 1 / Math.Sqrt(ch); total *= k; for (int b = 0; b < bands.Length; b++) bands[b] *= k; }
            int peak = 0; for (int b = 1; b < bands.Length; b++) if (bands[b] > bands[peak]) peak = b;
            outp.Add(string.Format("channels={0}, rate={1}, windows={2}", ch, rate, windows));
            for (int b = 0; b < names.Length; b++)
                outp.Add(string.Format("{0,7} Hz  {1,8} dBFS", names[b], Db(bands[b])));
            outp.Add(string.Format("total RMS: {0} dBFS   loudest band: {1} Hz", Db(total), names[peak]));
            return outp.ToArray();
        }
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp

foreach ($d in $devices) {
    "================ " + $d.name + " ================"
    $raw = $null
    if ($d.chain -and (Test-Path -LiteralPath $d.chain)) {
        $raw = [IO.File]::ReadAllBytes($d.chain)
        $text = [Text.Encoding]::UTF8.GetString($raw)
        $bypassed = [regex]::Replace($text, '(?m)^[ \t]*VSTPlugin:', '# VSTPlugin:')
        $bypassed = [regex]::Replace($bypassed, '(?m)^[ \t]*Filter 1:', '# Filter 1:')
        if ($bypassed -ne $text) {
            [IO.File]::WriteAllText($d.chain, $bypassed, $utf8)
            Start-Sleep -Milliseconds 1200
            "  (обработка временно отключена для замера)"
        }
    }
    try {
        [NoiseSpectrum.Program]::Run($d.id, $Seconds) | ForEach-Object { '  ' + $_ }
    } finally {
        if ($raw) {
            [IO.File]::WriteAllBytes($d.chain, $raw)
            Start-Sleep -Milliseconds 800
            "  (настройки восстановлены: " + ([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($d.chain)) -eq [Text.Encoding]::UTF8.GetString($raw)) + ")"
        }
    }
    ""
}
