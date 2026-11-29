# SPECTRUM ANALYSIS of the mic: octave-band levels of the room noise and of the user's speech.
# Phase 1 (user quiet) is captured as the noise reference. Phase 2 starts after the user clicks OK in a
# topmost message box and speaks for SpeechSeconds; every captured window keeps its own spectrum, then
# windows are split into speech/noise by their level. Audio is held in memory only; nothing is played or
# written to disk.
param(
    [int]$NoiseSeconds = 6,
    [int]$SpeechSeconds = 15,
    # the gate outputs digital silence in a quiet room and the current low cut shapes the spectrum, so both
    # lines are temporarily commented out for the measurement; the file bytes are restored in finally{}
    [string]$MicConfig = 'C:\Program Files\EqualizerAPO\config\micMini.txt'
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$utf8 = New-Object Text.UTF8Encoding $false
$raw = [IO.File]::ReadAllBytes($MicConfig)
try {
    $text = [Text.Encoding]::UTF8.GetString($raw)
    $bypassed = [regex]::Replace($text, '(?m)^[ \t]*VSTPlugin:', '# VSTPlugin:')
    $bypassed = [regex]::Replace($bypassed, '(?m)^[ \t]*Filter 1:', '# Filter 1:')
    if ($bypassed -eq $text) { throw "gate/low-cut lines not found in $MicConfig" }
    [IO.File]::WriteAllText($MicConfig, $bypassed, $utf8)
    Start-Sleep -Milliseconds 1200          # let Equalizer APO reload the file
    "gate and low cut temporarily bypassed for the measurement (original file will be restored)"
$src = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

namespace MicSpectrum
{
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    public class MMDeviceEnumerator { }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDeviceEnumerator
    {
        [PreserveSig] int EnumAudioEndpoints(int dataFlow, uint stateMask, out IntPtr devices);
        [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IntPtr endpoint);
        [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IntPtr device);
        [PreserveSig] int RegisterEndpointNotificationCallback(IntPtr client);
        [PreserveSig] int UnregisterEndpointNotificationCallback(IntPtr client);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDevice
    {
        [PreserveSig] int Activate(ref Guid iid, uint clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object iface);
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

    public static class Program
    {
        const int Fft = 8192;
        static int rate = 48000;
        static float[] buf = new float[65536];

        class Window { public double rms; public double[] spec; }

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

        // collects per-window RMS and per-window Hann power spectra (non-overlapping Fft-sized windows)
        static List<Window> Analyze(IAudioCaptureClient cc, int seconds)
        {
            List<Window> windows = new List<Window>();
            double[] re = new double[Fft], im = new double[Fft];
            double[] hann = new double[Fft];
            for (int i = 0; i < Fft; i++) hann[i] = 0.5 * (1 - Math.Cos(2 * Math.PI * i / (Fft - 1)));
            DateTime until = DateTime.UtcNow.AddSeconds(seconds);
            long carried = 0; double carrySum = 0;
            while (DateTime.UtcNow < until)
            {
                Thread.Sleep(40);
                IntPtr data; uint frames, flags; long pos, qpc; int hr;
                while ((hr = cc.GetBuffer(out data, out frames, out flags, out pos, out qpc)) == 0)
                {
                    int count = (int)frames;
                    if (count > buf.Length) buf = new float[count];
                    if (count > 0 && data != IntPtr.Zero) Marshal.Copy(data, buf, 0, count);
                    cc.ReleaseBuffer(frames);
                    int idx = 0;
                    while (idx < count)
                    {
                        int take = Math.Min(count - idx, Fft - (int)carried);
                        for (int i = 0; i < take; i++)
                        {
                            double v = buf[idx + i];
                            carrySum += v * v;
                            re[carried + i] = v * hann[carried + i];
                            im[carried + i] = 0;
                        }
                        carried += take; idx += take;
                        if (carried == Fft)
                        {
                            ComputeFft(re, im);
                            Window w = new Window();
                            w.rms = Math.Sqrt(carrySum / Fft);
                            w.spec = new double[Fft / 2];
                            for (int k = 0; k < Fft / 2; k++) w.spec[k] = re[k] * re[k] + im[k] * im[k];
                            windows.Add(w);
                            carrySum = 0; carried = 0;
                        }
                    }
                }
                if (hr != 0 && hr != unchecked((int)0x08890001)) throw new Exception("GetBuffer failed 0x" + hr.ToString("x8"));
            }
            return windows;
        }

        // octave-band RMS (dBFS) over a set of windows; Hann correction restores the amplitude scale
        static double[] Bands(List<Window> windows)
        {
            double[] edges = { 20, 44.7, 89.4, 178, 356, 711, 1423, 2845, 5690, 11380, 20000 };
            double binHz = (double)rate / Fft;
            double[] outp = new double[edges.Length - 1];
            if (windows.Count == 0) return outp;
            for (int b = 0; b < outp.Length; b++)
            {
                double sum = 0;
                int from = (int)(edges[b] / binHz), to = Math.Min((int)(edges[b + 1] / binHz), Fft / 2 - 1);
                if (from > to) { outp[b] = 0; continue; }
                foreach (Window w in windows) for (int k = from; k <= to; k++) sum += w.spec[k];
                // Parseval for the Hann window: RMS_band = sqrt(2 * meanK(band power)) / N / 0.6124, so that the
                // bands of one window add up to the time-domain RMS of that window
                outp[b] = Math.Sqrt(2 * sum / windows.Count) / Fft / 0.6124;
            }
            return outp;
        }

        static double TotalRms(List<Window> windows)
        {
            double s = 0; foreach (Window w in windows) s += w.rms * w.rms;
            return windows.Count > 0 ? Math.Sqrt(s / windows.Count) : 0;
        }

        public static int Run(string endpointId, int noiseSeconds, int speechSeconds)
        {
            object o = Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("BCDE0395-E52F-467C-8E3D-C4579291692E"), true));
            IMMDeviceEnumerator en = (IMMDeviceEnumerator)o;
            IntPtr devPtr;
            int hr = en.GetDevice(endpointId, out devPtr);
            if (hr != 0) { Console.WriteLine("GetDevice failed 0x" + hr.ToString("x8")); return 1; }
            IMMDevice dev = (IMMDevice)Marshal.GetObjectForIUnknown(devPtr);
            Guid iidClient = new Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2"), iidCap = new Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317"), empty = Guid.Empty;
            object oc;
            hr = dev.Activate(ref iidClient, 0x17, IntPtr.Zero, out oc);
            if (hr != 0) { Console.WriteLine("Activate failed 0x" + hr.ToString("x8")); return 1; }
            IAudioClient client = (IAudioClient)oc;
            IntPtr fmt;
            client.GetMixFormat(out fmt);
            rate = Marshal.ReadInt32(fmt, 4);
            hr = client.Initialize(0, 0, 10000000, 0, fmt, ref empty);
            if (hr != 0) { Console.WriteLine("Initialize failed 0x" + hr.ToString("x8")); return 1; }
            object occ;
            hr = client.GetService(ref iidCap, out occ);
            if (hr != 0) { Console.WriteLine("GetService failed 0x" + hr.ToString("x8")); return 1; }
            IAudioCaptureClient cc = (IAudioCaptureClient)occ;
            client.Start();

            Console.WriteLine("Phase 1: noise, " + noiseSeconds + " s (keep quiet)...");
            List<Window> noise = Analyze(cc, noiseSeconds);

            Console.WriteLine("Phase 2: speech, " + speechSeconds + " s (a message box will appear - click OK and speak).");
            Form f = new Form();
            f.TopMost = true;
            f.StartPosition = FormStartPosition.CenterScreen;
            f.Size = new System.Drawing.Size(1, 1);
            f.ShowInTaskbar = false;
            f.Show();
            Application.DoEvents();
            MessageBox.Show(f, "Нажмите ОК и говорите обычным голосом " + speechSeconds + " секунд.", "ГОВОРИТЕ", MessageBoxButtons.OK, MessageBoxIcon.Information);
            f.Close();
            List<Window> phase2 = Analyze(cc, speechSeconds);
            client.Stop();

            // split phase 2 by window level: windows >= split count as speech, below as noise
            List<double> sorted = new List<double>();
            foreach (Window w in phase2) sorted.Add(w.rms);
            sorted.Sort();
            double split = sorted.Count > 0 ? sorted[sorted.Count / 2] : 0;
            // move the split upward until the "speech" part is clearly louder than the noise reference
            double noiseRef = TotalRms(noise);
            for (int i = sorted.Count / 2; i < sorted.Count; i++)
            {
                if (sorted[i] > Math.Max(noiseRef * 1.6, 0.0005)) { split = sorted[i]; break; }
            }
            List<Window> speech = new List<Window>(), extra = new List<Window>();
            foreach (Window w in phase2) (w.rms >= split ? speech : extra).Add(w);

            string[] names = { "31.5", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k" };
            double[] noiseBands = Bands(noise), speechBands = Bands(speech);
            double speechRms = TotalRms(speech), extraMax = 0;
            foreach (Window w in extra) if (w.rms > extraMax) extraMax = w.rms;

            Console.WriteLine();
            Console.WriteLine("band(Hz)    noise dBFS   speech dBFS   speech/noise");
            for (int b = 0; b < names.Length; b++)
            {
                double ratio = speechBands[b] > 1e-9 && noiseBands[b] > 1e-9 ? 20 * Math.Log10(speechBands[b] / noiseBands[b]) : double.NaN;
                Console.WriteLine(string.Format("{0,7}     {1,9}     {2,9}      {3,6} dB", names[b], Db(noiseBands[b]), Db(speechBands[b]), double.IsNaN(ratio) ? "-" : ratio.ToString("0")));
            }
            Console.WriteLine();
            Console.WriteLine("noise reference RMS: " + Db(noiseRef) + " dBFS  (" + noise.Count + " windows of " + Fft / (double)rate * 1000 + " ms)");
            Console.WriteLine("speech windows: " + speech.Count + "/" + phase2.Count + "  total RMS: " + Db(speechRms) + " dBFS");
            double speechMin = double.MaxValue; foreach (Window w in speech) if (w.rms < speechMin) speechMin = w.rms;
            if (speech.Count > 0) Console.WriteLine("quietest speech window: " + Db(speechMin) + " dBFS / loudest pause window in speech phase: " + Db(extraMax) + " dBFS");
            int best = 1; double bestV = 0;
            for (int b = 1; b < 5; b++) if (speechBands[b] > bestV) { bestV = speechBands[b]; best = b; }
            Console.WriteLine("strongest speech band below 500 Hz: " + names[best] + " Hz (" + Db(bestV) + " dBFS)");
            if (speech.Count == 0 || TotalRms(speech) < noiseRef * 1.3)
                Console.WriteLine("WARNING: no speech detected in phase 2 - the windows are at the noise level.");
            Marshal.ReleaseComObject(cc); Marshal.ReleaseComObject(client); Marshal.ReleaseComObject(dev); Marshal.ReleaseComObject(en);
            return 0;
        }
    }
}
'@
Add-Type -TypeDefinition $src -ReferencedAssemblies System.Windows.Forms, System.Drawing -Language CSharp
[MicSpectrum.Program]::Run('{0.0.1.00000000}.{b69780fa-b021-4d10-9d3b-f37421741c95}', $NoiseSeconds, $SpeechSeconds)
} finally {
    [IO.File]::WriteAllBytes($MicConfig, $raw)
    Start-Sleep -Milliseconds 800
    "original micMini.txt restored: " + ([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($MicConfig)) -eq [Text.Encoding]::UTF8.GetString($raw))
}

