# VOICE + NOISE on every capture device: for each device, ~6 s of room noise, then (after ONE message box)
# ~12 s of speech per device, captured in sequence. Per-window spectra are kept, windows are split into
# speech/pause by level, and octave bands are reported per device.
# For managed devices the gate and low-cut lines are temporarily commented out (bytes restored at the end);
# devices without a chain file (Realtek) are measured as-is with their vendor processing.
param(
    [int]$NoiseSeconds = 6,
    [int]$SpeechSeconds = 12
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$utf8 = New-Object Text.UTF8Encoding $false

$devices = @(
    @{ name = 'ZINGYOU ZY-UA2';  id = '{0.0.1.00000000}.{0370d9cc-e6ad-4b9d-87d7-f4b74ef60bad}'; chain = 'C:\Program Files\EqualizerAPO\config\chain-0370d9cce6ad.txt' },
    @{ name = 'Realtek array';   id = '{0.0.1.00000000}.{7d895b34-0fc5-45c5-996d-781e578b11f0}'; chain = '' },
    @{ name = 'МикрофонМИНИ';    id = '{0.0.1.00000000}.{b69780fa-b021-4d10-9d3b-f37421741c95}'; chain = 'C:\Program Files\EqualizerAPO\config\micMini.txt' }
)

$src = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

namespace VoiceAll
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

    public class CaptureResult
    {
        public List<Window> Windows = new List<Window>();
        public int Channels;
        public int Rate;
        public string Error;
    }

    public class Window { public double rms; public double[] spec; }

    public static class Program
    {
        const int Fft = 8192;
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

        public static CaptureResult Capture(string endpointId, int seconds)
        {
            CaptureResult res = new CaptureResult();
            IMMDeviceEnumerator en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
            IntPtr dp;
            int hr = en.GetDevice(endpointId, out dp);
            if (hr != 0) { res.Error = "GetDevice 0x" + hr.ToString("x8"); return res; }
            IMMDevice dev = (IMMDevice)Marshal.GetObjectForIUnknown(dp);
            Guid ic = new Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2"), ica = new Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317"), empty = Guid.Empty;
            object oc;
            hr = dev.Activate(ref ic, 0x17, IntPtr.Zero, out oc);
            if (hr != 0) { res.Error = "Activate 0x" + hr.ToString("x8"); return res; }
            IAudioClient client = (IAudioClient)oc;
            IntPtr fmt;
            client.GetMixFormat(out fmt);
            res.Channels = Marshal.ReadInt16(fmt, 2);
            res.Rate = Marshal.ReadInt32(fmt, 4);
            hr = client.Initialize(0, 0, 10000000, 0, fmt, ref empty);
            if (hr != 0) { res.Error = "Initialize 0x" + hr.ToString("x8"); return res; }
            object occ;
            hr = client.GetService(ref ica, out occ);
            if (hr != 0) { res.Error = "GetService 0x" + hr.ToString("x8"); return res; }
            IAudioCaptureClient cc = (IAudioCaptureClient)occ;
            client.Start();

            double[] re = new double[Fft], im = new double[Fft];
            double[] hann = new double[Fft];
            for (int i = 0; i < Fft; i++) hann[i] = 0.5 * (1 - Math.Cos(2 * Math.PI * i / (Fft - 1)));
            double carrySum = 0; long carried = 0;
            DateTime until = DateTime.UtcNow.AddSeconds(seconds);
            while (DateTime.UtcNow < until)
            {
                Thread.Sleep(40);
                IntPtr data; uint frames, flags; long p, q; int gr;
                while ((gr = cc.GetBuffer(out data, out frames, out flags, out p, out q)) == 0)
                {
                    int count = (int)frames * res.Channels;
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
                            res.Windows.Add(w);
                            carrySum = 0; carried = 0;
                        }
                    }
                }
                if (gr != 0 && gr != unchecked((int)0x08890001)) { client.Stop(); res.Error = "GetBuffer 0x" + gr.ToString("x8"); return res; }
            }
            client.Stop();
            Marshal.ReleaseComObject(cc); Marshal.ReleaseComObject(client); Marshal.ReleaseComObject(dev); Marshal.ReleaseComObject(en);
            return res;
        }

        static string Db(double x) { return x > 1e-9 ? (20 * Math.Log10(x)).ToString("0.0") : "<-180"; }

        static double TotalRms(List<Window> windows, int channels)
        {
            double s = 0; foreach (Window w in windows) s += w.rms * w.rms;
            return windows.Count > 0 ? Math.Sqrt(s / windows.Count) / Math.Sqrt(channels) : 0;
        }

        // octave-band RMS (dBFS), Parseval-consistent, channel-mix normalised
        static double[] Bands(List<Window> windows, int channels, int rate)
        {
            double[] edges = { 20, 44.7, 89.4, 178, 356, 711, 1423, 2845, 5690, 11380, 20000 };
            double binHz = (double)rate / Fft;
            string[] names = { "31.5", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k" };
            double[] outp = new double[names.Length];
            if (windows.Count == 0) return outp;
            double norm = 1 / Math.Sqrt(channels);
            for (int b = 0; b < outp.Length; b++)
            {
                double sum = 0;
                int from = (int)(edges[b] / binHz), to = Math.Min((int)(edges[b + 1] / binHz), Fft / 2 - 1);
                if (from > to) continue;
                foreach (Window w in windows) for (int k = from; k <= to; k++) sum += w.spec[k];
                outp[b] = Math.Sqrt(2 * sum / windows.Count) / Fft / 0.6124 * norm;
            }
            return outp;
        }

        public static void Report(string label, CaptureResult noise, CaptureResult speech, double speechSplitHint)
        {
            string[] names = { "31.5", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k" };
            double noiseRef = TotalRms(noise.Windows, noise.Channels);
            // split speech windows by level: windows clearly above the noise floor count as speech
            List<double> sorted = new List<double>();
            foreach (Window w in speech.Windows) sorted.Add(w.rms / Math.Sqrt(speech.Channels));
            sorted.Sort();
            double split = double.MaxValue;
            for (int i = 0; i < sorted.Count; i++)
                if (sorted[i] > Math.Max(noiseRef * 1.6, 0.0005)) { split = sorted[i] * Math.Sqrt(speech.Channels); break; }
            List<Window> voiced = new List<Window>(), pause = new List<Window>();
            foreach (Window w in speech.Windows) (w.rms >= split ? voiced : pause).Add(w);

            double[] nb = Bands(noise.Windows, noise.Channels, noise.Rate), sb = Bands(voiced, speech.Channels, speech.Rate);
            double speechRms = TotalRms(voiced, speech.Channels);
            double pauseMax = 0; foreach (Window w in pause) { double r = w.rms / Math.Sqrt(w.spec == null ? 1 : speech.Channels); if (r > pauseMax) pauseMax = r; }
            double speechMin = double.MaxValue; foreach (Window w in voiced) { double r = w.rms / Math.Sqrt(speech.Channels); if (r < speechMin) speechMin = r; }

            Console.WriteLine("--- " + label + " ---");
            if (noise.Error != null || speech.Error != null) { Console.WriteLine("    error: " + (noise.Error ?? speech.Error)); return; }
            for (int b = 0; b < names.Length; b++)
            {
                double ratio = sb[b] > 1e-9 && nb[b] > 1e-9 ? 20 * Math.Log10(sb[b] / nb[b]) : double.NaN;
                Console.WriteLine(string.Format("    {0,7} Hz   noise {1,8}   speech {2,8}   {3,6}", names[b], Db(nb[b]), Db(sb[b]), double.IsNaN(ratio) ? "-" : "+" + ratio.ToString("0") + " dB"));
            }
            Console.WriteLine("    noise total: " + Db(noiseRef) + " dBFS   speech total: " + Db(speechRms) + " dBFS   (speech windows " + voiced.Count + "/" + speech.Windows.Count + ")");
            if (voiced.Count > 0 && pause.Count > 0)
                Console.WriteLine("    quietest speech window: " + Db(speechMin) + " dBFS   loudest pause window: " + Db(pauseMax) + " dBFS");
            int best = 0; double bestV = 0;
            for (int b = 0; b < 5; b++) if (sb[b] > bestV) { bestV = sb[b]; best = b; }
            if (bestV > 1e-9) Console.WriteLine("    strongest speech band below 500 Hz: " + names[best] + " Hz");
            if (speechRms < noiseRef * 1.3 || voiced.Count == 0)
                Console.WriteLine("    WARNING: speech is at the noise level - nothing was captured (device muted at the transmitter?)");
        }

        public static void Prompt(string text, string title)
        {
            Form f = new Form();
            f.TopMost = true;
            f.StartPosition = FormStartPosition.CenterScreen;
            f.Size = new System.Drawing.Size(1, 1);
            f.ShowInTaskbar = false;
            f.Show();
            Application.DoEvents();
            MessageBox.Show(f, text, title, MessageBoxButtons.OK, MessageBoxIcon.Information);
            f.Close();
        }
    }
}
'@
Add-Type -TypeDefinition $src -ReferencedAssemblies System.Windows.Forms, System.Drawing -Language CSharp

# bypass gate + low cut on managed chain files for the whole measurement
$bypassed = @()
foreach ($d in $devices) {
    if ($d.chain -and (Test-Path -LiteralPath $d.chain)) {
        $raw = [IO.File]::ReadAllBytes($d.chain)
        $text = [Text.Encoding]::UTF8.GetString($raw)
        $new = [regex]::Replace($text, '(?m)^[ \t]*VSTPlugin:', '# VSTPlugin:')
        $new = [regex]::Replace($new, '(?m)^[ \t]*Filter 1:', '# Filter 1:')
        if ($new -ne $text) {
            [IO.File]::WriteAllText($d.chain, $new, $utf8)
            $bypassed += , @($d.chain, $raw)
            "обработка временно отключена: " + $d.name
        }
    }
}
Start-Sleep -Milliseconds 1200

try {
    $results = @{}
    foreach ($d in $devices) {
        "замер шума: " + $d.name + " (тихо!)"
        $results[$d.id + ':noise'] = [VoiceAll.Program]::Capture($d.id, $NoiseSeconds)
    }
    [VoiceAll.Program]::Prompt("Нажмите ОК и говорите обычным голосом около " + ($SpeechSeconds * $devices.Count) + " секунд - скрипт по очереди запишет все микрофоны.", "ГОВОРИТЕ")
    foreach ($d in $devices) {
        "замер голоса: " + $d.name
        $results[$d.id + ':speech'] = [VoiceAll.Program]::Capture($d.id, $SpeechSeconds)
    }
    ""
    foreach ($d in $devices) {
        [VoiceAll.Program]::Report($d.name, $results[$d.id + ':noise'], $results[$d.id + ':speech'], 0)
        ""
    }
} finally {
    foreach ($pair in $bypassed) {
        [IO.File]::WriteAllBytes($pair[0], $pair[1])
        "настройки восстановлены: " + $pair[0]
    }
}
