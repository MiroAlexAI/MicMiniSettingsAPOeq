# TEST WITH A STEADY ACOUSTIC SOURCE: a quiet two-tone signal is played on the laptop speakers while the mic
# is captured with its hardware gain alternating max / mid / min. The speaker path is constant, so the level
# ratio between windows equals the effect of the gain setting.
# Nothing is written to disk; the speaker volume is not touched; the mic volume/mute are restored in finally{}.
# If the speakers are muted or near zero volume the script exits without playing anything.
param(
    [string]$MicId = '{0.0.1.00000000}.{b69780fa-b021-4d10-9d3b-f37421741c95}',
    [string]$SpeakerId = '{0.0.0.00000000}.{ac1042f6-d981-4b23-ae3e-ad4b9e419690}',
    [int]$WindowMs = 2500
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$src = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

namespace MicDiag4
{
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    public class MMDeviceEnumerator { }

    [StructLayout(LayoutKind.Sequential)]
    public struct WAVEFORMATEX { public ushort wFormatTag, nChannels; public uint nSamplesPerSec, nAvgBytesPerSec; public ushort nBlockAlign, wBitsPerSample, cbSize; }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDeviceEnumerator
    {
        [PreserveSig] int EnumAudioEndpoints(int dataFlow, uint dwStateMask, out IntPtr ppDevices);
        [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IntPtr ppEndpoint);
        [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string pwstrId, out IMMDevice ppDevice);
        [PreserveSig] int RegisterEndpointNotificationCallback(IntPtr pClient);
        [PreserveSig] int UnregisterEndpointNotificationCallback(IntPtr pClient);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDevice
    {
        [PreserveSig] int Activate(ref Guid iid, uint dwClsCtx, IntPtr pActivationParams, [MarshalAs(UnmanagedType.IUnknown)] out object ppInterface);
        [PreserveSig] int OpenPropertyStore(uint stgmAccess, out IntPtr ppProperties);
        [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string ppstrId);
        [PreserveSig] int GetState(out uint pdwState);
    }

    [ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IAudioEndpointVolume
    {
        [PreserveSig] int RegisterControlChangeNotify(IntPtr pNotify);
        [PreserveSig] int UnregisterControlChangeNotify(IntPtr pNotify);
        [PreserveSig] int GetChannelCount(out uint pnChannelCount);
        [PreserveSig] int SetMasterVolumeLevel(float fLevelDB, ref Guid pguidEventContext);
        [PreserveSig] int SetMasterVolumeLevelScalar(float fLevel, ref Guid pguidEventContext);
        [PreserveSig] int GetMasterVolumeLevel(out float pfLevelDB);
        [PreserveSig] int GetMasterVolumeLevelScalar(out float pfLevel);
        [PreserveSig] int SetChannelVolumeLevel(uint nChannel, float fLevelDB, ref Guid pguidEventContext);
        [PreserveSig] int SetChannelVolumeLevelScalar(uint nChannel, float fLevel, ref Guid pguidEventContext);
        [PreserveSig] int GetChannelVolumeLevel(uint nChannel, out float pfLevelDB);
        [PreserveSig] int GetChannelVolumeLevelScalar(uint nChannel, out float pfLevel);
        [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool bMute, ref Guid pguidEventContext);
        [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool pbMute);
        [PreserveSig] int GetVolumeStepInfo(out uint pnStep, out uint pnStepCount);
        [PreserveSig] int VolumeStepUp(ref Guid pguidEventContext);
        [PreserveSig] int VolumeStepDown(ref Guid pguidEventContext);
        [PreserveSig] int QueryHardwareSupport(out uint pdwHardwareSupportMask);
        [PreserveSig] int GetVolumeRange(out float pflVolumeMindB, out float pflVolumeMaxdB, out float pflVolumeIncrementdB);
    }

    [ComImport, Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IAudioClient
    {
        [PreserveSig] int Initialize(int ShareMode, int StreamFlags, long hnsBufferDuration, long hnsPeriodicity, IntPtr pFormat, ref Guid AudioSessionGuid);
        [PreserveSig] int GetBufferSize(out uint pnBufferSize);
        [PreserveSig] int GetStreamLatency(out long phnLatency);
        [PreserveSig] int GetCurrentPadding(out uint pnPadding);
        [PreserveSig] int IsFormatSupported(int ShareMode, IntPtr pFormat, out IntPtr ppClosestMatch);
        [PreserveSig] int GetMixFormat(out IntPtr ppDeviceFormat);
        [PreserveSig] int GetDevicePeriod(out long phnsDefaultDevicePeriod, out long phnsMinimumDevicePeriod);
        [PreserveSig] int Start();
        [PreserveSig] int Stop();
        [PreserveSig] int Reset();
        [PreserveSig] int SetEventHandle(IntPtr eventHandle);
        [PreserveSig] int GetService(ref Guid riid, [MarshalAs(UnmanagedType.IUnknown)] out object ppv);
    }

    [ComImport, Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IAudioCaptureClient
    {
        [PreserveSig] int GetBuffer(out IntPtr pData, out uint pNumFramesAvailable, out uint pdwFlags, out long pu64DevicePosition, out long pu64QPCPosition);
        [PreserveSig] int ReleaseBuffer(uint pNumFramesRead);
        [PreserveSig] int GetNextPacketSize(out uint pNumFramesInNextPacket);
    }

    [ComImport, Guid("F294ACFC-3146-4483-A7BF-ADDCA7C260E2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IAudioRenderClient
    {
        [PreserveSig] int GetBuffer(uint NumFramesRequested, out IntPtr ppData);
        [PreserveSig] int ReleaseBuffer(uint NumFramesWritten, uint dwFlags);
    }

    public static class Program
    {
        static Guid IID_Vol = new Guid("5CDF2C82-841E-4546-9722-0CF74078229A");
        static Guid IID_Client = new Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2");
        static Guid IID_Capture = new Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317");
        static Guid IID_Render = new Guid("F294ACFC-3146-4483-A7BF-ADDCA7C260E2");
        static Guid Empty = Guid.Empty;
        static string H(int hr) { return "0x" + hr.ToString("x8"); }
        static string Db(double x) { return x > 0 ? (20 * Math.Log10(x)).ToString("0.0") : "-inf"; }

        class Acc { public double sum; public double peak; public long frames; public double Rms() { return frames > 0 ? Math.Sqrt(sum / frames) : 0; } }

        static int Drain(IAudioCaptureClient cc, Acc a)
        {
            IntPtr data; uint n, flags; long pos, qpc; int gr;
            while ((gr = cc.GetBuffer(out data, out n, out flags, out pos, out qpc)) == 0)
            {
                double local = 0;
                for (uint i = 0; i < n && data != IntPtr.Zero; i++)
                {
                    float v = (float)Marshal.PtrToStructure(new IntPtr(data.ToInt64() + i * 4), typeof(float));
                    double ab = Math.Abs(v);
                    local += v * v;
                    if (ab > a.peak) a.peak = ab;
                }
                a.sum += local; a.frames += n;
                cc.ReleaseBuffer(n);
            }
            return gr == unchecked((int)0x08890001) ? 0 : gr;
        }

        public static void Run(string micId, string spkId, int windowMs)
        {
            IMMDeviceEnumerator en = (IMMDeviceEnumerator)new MMDeviceEnumerator();
            IMMDevice mic, spk;
            int hr = en.GetDevice(micId, out mic);
            if (hr != 0) { Console.WriteLine("mic GetDevice failed " + H(hr)); return; }
            hr = en.GetDevice(spkId, out spk);
            if (hr != 0) { Console.WriteLine("speaker GetDevice failed " + H(hr)); return; }

            object ovs = null, ovm = null;
            Guid g = IID_Vol;
            hr = spk.Activate(ref g, 0x17, IntPtr.Zero, out ovs);
            if (hr != 0) { Console.WriteLine("speaker volume activate failed " + H(hr)); return; }
            IAudioEndpointVolume sv = (IAudioEndpointVolume)ovs;
            float sVol; bool sMute; sv.GetMasterVolumeLevelScalar(out sVol); sv.GetMute(out sMute);
            Console.WriteLine("speaker endpoint: volume=" + sVol.ToString("0.000") + ", mute=" + sMute);
            if (sMute || sVol < 0.05f) { Console.WriteLine("speakers are muted or near zero volume - nothing played, nothing changed."); return; }

            hr = mic.Activate(ref g, 0x17, IntPtr.Zero, out ovm);
            if (hr != 0) { Console.WriteLine("mic volume activate failed " + H(hr)); return; }
            IAudioEndpointVolume mv = (IAudioEndpointVolume)ovm;
            float origDb; bool origMute; float min, max, inc;
            mv.GetMasterVolumeLevel(out origDb); mv.GetMute(out origMute);
            mv.GetVolumeRange(out min, out max, out inc);
            Console.WriteLine("mic before: level=" + origDb.ToString("0.000") + " dB, mute=" + origMute);

            IAudioClient rc = null, cc0 = null; bool started = false;
            try
            {
                // ---- render stream on the speakers (mix format, expected 32-bit float) ----
                object or = null, oc = null;
                g = IID_Client; hr = spk.Activate(ref g, 0x17, IntPtr.Zero, out or);
                if (hr != 0) { Console.WriteLine("speaker client activate failed " + H(hr)); return; }
                rc = (IAudioClient)or;
                IntPtr rfmt; hr = rc.GetMixFormat(out rfmt);
                if (hr != 0) { Console.WriteLine("speaker GetMixFormat failed " + H(hr)); return; }
                WAVEFORMATEX rw = (WAVEFORMATEX)Marshal.PtrToStructure(rfmt, typeof(WAVEFORMATEX));
                Guid sub = (Guid)Marshal.PtrToStructure(new IntPtr(rfmt.ToInt64() + 24), typeof(Guid));
                bool isFloat = rw.wFormatTag == 3 || (rw.wFormatTag == 0xFFFE && sub == new Guid("00000003-0000-0010-8000-00aa00389b71"));
                Console.WriteLine("speaker mix format: " + rw.nChannels + " ch, " + rw.nSamplesPerSec + " Hz, " + rw.wBitsPerSample + "-bit" + (isFloat ? " float" : " (NOT float)"));
                if (!isFloat || rw.wBitsPerSample != 32) { Console.WriteLine("unsupported speaker mix format - nothing played."); return; }
                hr = rc.Initialize(0, 0, 2000000, 0, rfmt, ref Empty);
                if (hr != 0) { Console.WriteLine("speaker Initialize failed " + H(hr)); return; }
                uint rbuf; rc.GetBufferSize(out rbuf);
                object orr = null; hr = rc.GetService(ref IID_Render, out orr);
                if (hr != 0 || orr == null) { Console.WriteLine("speaker GetService failed " + H(hr)); return; }
                IAudioRenderClient rr = (IAudioRenderClient)orr;

                // ---- capture stream on the mic (mix format, 32-bit float mono) ----
                g = IID_Client; hr = mic.Activate(ref g, 0x17, IntPtr.Zero, out oc);
                if (hr != 0) { Console.WriteLine("mic client activate failed " + H(hr)); return; }
                cc0 = (IAudioClient)oc;
                IntPtr cfmt; hr = cc0.GetMixFormat(out cfmt);
                if (hr != 0) { Console.WriteLine("mic GetMixFormat failed " + H(hr)); return; }
                WAVEFORMATEX cw = (WAVEFORMATEX)Marshal.PtrToStructure(cfmt, typeof(WAVEFORMATEX));
                if (cw.nChannels != 1 || cw.wBitsPerSample != 32) { Console.WriteLine("unexpected mic mix format: " + cw.nChannels + " ch " + cw.wBitsPerSample + "-bit"); return; }
                hr = cc0.Initialize(0, 0, 1000000, 0, cfmt, ref Empty);
                if (hr != 0) { Console.WriteLine("mic Initialize failed " + H(hr)); return; }
                object ocr = null; hr = cc0.GetService(ref IID_Capture, out ocr);
                if (hr != 0 || ocr == null) { Console.WriteLine("mic GetService failed " + H(hr)); return; }
                IAudioCaptureClient cc = (IAudioCaptureClient)ocr;

                // ---- timeline: 1.0 s lead-in, then for each gain: 0.6 s settle + windowMs measured ----
                float mid = (min + max) / 2;
                float[] targets = { max, mid, min, max, mid, min };
                List<double> atMax = new List<double>(), atMid = new List<double>(), atMin = new List<double>();
                int settleMs = 600, leadMs = 1000;
                int totalMs = leadMs + targets.Length * (settleMs + windowMs) + 400;   // + tail so the tone outlasts the last window
                long totalFrames = (long)(rw.nSamplesPerSec * (totalMs / 1000.0));

                mv.SetMute(false, ref Empty);
                mv.SetMasterVolumeLevel(max, ref Empty);
                hr = rc.Start(); if (hr != 0) { Console.WriteLine("speaker Start failed " + H(hr)); return; }
                started = true;
                hr = cc0.Start(); if (hr != 0) { Console.WriteLine("mic Start failed " + H(hr)); return; }

                long written = 0; double twoPi = 2 * Math.PI;
                DateTime t0 = DateTime.UtcNow; int phase = 0; Acc acc = new Acc(); bool measuring = false;
                Console.WriteLine("playing: gain sequence max(32) / mid(16) / min(0) dB, " + (totalMs / 1000.0).ToString("0.0") + " s");
                while (true)
                {
                    // feed the speaker stream so that the buffer stays at least half full
                    uint pad; rc.GetCurrentPadding(out pad);
                    uint space = rbuf - pad;
                    if (space > rbuf / 2 || written == 0)
                    {
                        uint n = space;
                        if (written + n > totalFrames) n = (uint)(totalFrames - written);
                        if (n > 0)
                        {
                            IntPtr p;
                            hr = rr.GetBuffer(n, out p);
                            if (hr != 0) { Console.WriteLine("render GetBuffer failed " + H(hr)); return; }
                            for (uint f = 0; f < n; f++)
                            {
                                double t = (written + f) / (double)rw.nSamplesPerSec;
                                double fade = Math.Min(1.0, Math.Min(t / 0.03, (totalFrames / (double)rw.nSamplesPerSec - t) / 0.03));
                                float s = (float)(0.05 * fade * (Math.Sin(twoPi * 523.25 * t) + Math.Sin(twoPi * 783.99 * t)));
                                for (int ch = 0; ch < rw.nChannels; ch++) Marshal.StructureToPtr(s, new IntPtr(p.ToInt64() + ((f * rw.nChannels + ch) * 4)), false);
                            }
                            rr.ReleaseBuffer(n, 0);
                            written += n;
                        }
                    }

                    int gr = Drain(cc, acc);
                    if (gr != 0) { Console.WriteLine("GetBuffer failed " + H(gr)); return; }

                    double el = (DateTime.UtcNow - t0).TotalMilliseconds;
                    if (phase < targets.Length)
                    {
                        double phaseStart = leadMs + phase * (settleMs + windowMs);
                        if (!measuring && el >= phaseStart + settleMs) { measuring = true; acc = new Acc(); }
                        if (measuring && el >= phaseStart + settleMs + windowMs)
                        {
                            double rms = acc.Rms();
                            (targets[phase] == max ? atMax : targets[phase] == mid ? atMid : atMin).Add(rms);
                            Console.WriteLine("  gain " + targets[phase].ToString("0.000").PadLeft(7) + " dB : rms=" + Db(rms).PadLeft(6) + " dBFS  peak=" + Db(acc.peak).PadLeft(6) + " dBFS  frames=" + acc.frames);
                            measuring = false; phase++;
                            if (phase < targets.Length) mv.SetMasterVolumeLevel(targets[phase], ref Empty);
                        }
                    }
                    else if (pad == 0 && written >= totalFrames) break;
                    if (el > totalMs + 3000) break;
                    Thread.Sleep(15);
                }
                cc0.Stop(); rc.Stop(); started = false;

                Func<List<double>, double> mean = l => { double s = 0; foreach (double x in l) s += x * x; return l.Count > 0 ? Math.Sqrt(s / l.Count) : 0; };
                double a = mean(atMax), b = mean(atMid), c = mean(atMin);
                Console.WriteLine("RESULT: mean RMS  max(" + max.ToString("0.0") + " dB)=" + Db(a) + "  mid(" + mid.ToString("0.0") + " dB)=" + Db(b) + "  min(" + min.ToString("0.0") + " dB)=" + Db(c) + " dBFS");
                if (a > 0 && b > 0 && c > 0)
                    Console.WriteLine("          max-min = " + (20 * Math.Log10(a / c)).ToString("0.0") + " dB, max-mid = " + (20 * Math.Log10(a / b)).ToString("0.0") + " dB, mid-min = " + (20 * Math.Log10(b / c)).ToString("0.0") + " dB");
                else Console.WriteLine("          the mic did not pick up the tone (no signal above the noise floor).");
            }
            finally
            {
                if (started) { try { cc0.Stop(); rc.Stop(); } catch { } }
                mv.SetMute(origMute, ref Empty);
                mv.SetMasterVolumeLevel(origDb, ref Empty);
                float f; bool m; mv.GetMasterVolumeLevel(out f); mv.GetMute(out m);
                Console.WriteLine("mic after: level=" + f.ToString("0.000") + " dB, mute=" + m + "  (restored to original: " + (Math.Abs(f - origDb) < 0.01f && m == origMute) + ")");
            }
        }
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp
[MicDiag4.Program]::Run($MicId, $SpeakerId, $WindowMs)
