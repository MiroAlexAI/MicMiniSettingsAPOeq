# VERIFY that Equalizer APO is really active on the mic:
#   A) noise floor without tone (gate closed => expect silence),
#   B) level of a quiet tone from the speakers with the current config,
#   C) same tone with Preamp temporarily set to -20 dB in micMini.txt (=> expect B minus 20 dB),
#   D) same tone after restoring the file (=> expect B again).
# The file is restored in finally{}. Speaker volume is not touched. Nothing is written to disk except the temporary
# Preamp edit of micMini.txt.
param(
    [string]$MicId = '{0.0.1.00000000}.{b69780fa-b021-4d10-9d3b-f37421741c95}',
    [string]$SpeakerId = '{0.0.0.00000000}.{ac1042f6-d981-4b23-ae3e-ad4b9e419690}',
    [string]$MicConfig = 'C:\Program Files\EqualizerAPO\config\micMini.txt'
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$src = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Runtime.InteropServices;
using System.Threading;

namespace MicVerify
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
        static bool SameBytes(byte[] a, byte[] b)
        {
            if (a.Length != b.Length) return false;
            for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
            return true;
        }

        class Acc { public double sum; public double peak; public long frames; public double Rms() { return frames > 0 ? Math.Sqrt(sum / frames) : 0; } }

        static IAudioClient rc, cc0; static IAudioRenderClient rr; static IAudioCaptureClient cc;
        static uint rbuf; static uint rch; static uint rrate; static long toneFrames; static bool toneOn;

        static void Pump(int ms, Acc a)
        {
            DateTime until = DateTime.UtcNow.AddMilliseconds(ms);
            while (DateTime.UtcNow < until)
            {
                uint pad; rc.GetCurrentPadding(out pad);
                uint space = rbuf - pad;
                if (space > rbuf / 2)
                {
                    IntPtr p;
                    int hr = rr.GetBuffer(space, out p);
                    if (hr != 0) throw new Exception("render GetBuffer failed " + H(hr));
                    for (uint f = 0; f < space; f++)
                    {
                        float s = 0;
                        if (toneOn)
                        {
                            double t = toneFrames / (double)rrate;
                            double fade = Math.Min(1.0, t / 0.05);          // click-free start; clicks at the stop are acceptable
                            s = (float)(0.05 * fade * (Math.Sin(2 * Math.PI * 523.25 * t) + Math.Sin(2 * Math.PI * 783.99 * t)));
                            toneFrames++;
                        }
                        for (int ch = 0; ch < rch; ch++) Marshal.StructureToPtr(s, new IntPtr(p.ToInt64() + (((f * rch) + ch) * 4)), false);
                    }
                    rr.ReleaseBuffer(space, 0);
                }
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
                if (gr != unchecked((int)0x08890001)) throw new Exception("GetBuffer failed " + H(gr));
                Thread.Sleep(15);
            }
        }

        static string Measure(bool tone)
        {
            toneOn = false; toneFrames = 0;
            Pump(900, new Acc());                       // let the previous window drain
            if (tone) { toneOn = true; Pump(700, new Acc()); }   // tone lead-in, discarded
            Acc a = new Acc();
            Pump(2500, a);
            if (tone) { toneOn = false; }
            return "rms=" + Db(a.Rms()).PadLeft(6) + " dBFS  peak=" + Db(a.peak).PadLeft(6) + " dBFS" + (a.sum == 0 ? "  (digital silence)" : "");
        }

        public static void Run(string micId, string spkId, string micConfig)
        {
            byte[] raw = File.ReadAllBytes(micConfig);
            string original = Encoding.UTF8.GetString(raw);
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
            if (sMute || sVol < 0.05f) { Console.WriteLine("speakers are muted or near zero volume - cannot run the tone test."); return; }
            hr = mic.Activate(ref g, 0x17, IntPtr.Zero, out ovm);
            if (hr != 0) { Console.WriteLine("mic volume activate failed " + H(hr)); return; }
            IAudioEndpointVolume mv = (IAudioEndpointVolume)ovm;
            float origDb; bool origMute; mv.GetMasterVolumeLevel(out origDb); mv.GetMute(out origMute);

            bool started = false;
            try
            {
                object or = null, oc = null;
                g = IID_Client;
                hr = spk.Activate(ref g, 0x17, IntPtr.Zero, out or);
                if (hr != 0) { Console.WriteLine("speaker client activate failed " + H(hr)); return; }
                rc = (IAudioClient)or;
                IntPtr rfmt; rc.GetMixFormat(out rfmt);
                WAVEFORMATEX rw = (WAVEFORMATEX)Marshal.PtrToStructure(rfmt, typeof(WAVEFORMATEX));
                rch = rw.nChannels; rrate = rw.nSamplesPerSec;
                hr = rc.Initialize(0, 0, 2000000, 0, rfmt, ref Empty);
                if (hr != 0) { Console.WriteLine("speaker Initialize failed " + H(hr)); return; }
                rc.GetBufferSize(out rbuf);
                object orr = null; hr = rc.GetService(ref IID_Render, out orr);
                if (hr != 0 || orr == null) { Console.WriteLine("speaker GetService failed " + H(hr)); return; }
                rr = (IAudioRenderClient)orr;

                hr = mic.Activate(ref g, 0x17, IntPtr.Zero, out oc);
                if (hr != 0) { Console.WriteLine("mic client activate failed " + H(hr)); return; }
                cc0 = (IAudioClient)oc;
                IntPtr cfmt; cc0.GetMixFormat(out cfmt);
                WAVEFORMATEX cw = (WAVEFORMATEX)Marshal.PtrToStructure(cfmt, typeof(WAVEFORMATEX));
                hr = cc0.Initialize(0, 0, 1000000, 0, cfmt, ref Empty);
                if (hr != 0) { Console.WriteLine("mic Initialize failed " + H(hr)); return; }
                object ocr = null; hr = cc0.GetService(ref IID_Capture, out ocr);
                if (hr != 0 || ocr == null) { Console.WriteLine("mic GetService failed " + H(hr)); return; }
                cc = (IAudioCaptureClient)ocr;
                mv.SetMute(false, ref Empty);
                rc.Start(); cc0.Start(); started = true;
                Console.WriteLine("streams running (mic " + cw.nChannels + " ch " + cw.nSamplesPerSec + " Hz; speakers " + rch + " ch " + rrate + " Hz)");

                Console.WriteLine("A) noise floor, no tone           : " + Measure(false));
                string b = Measure(true);
                Console.WriteLine("B) tone, current config           : " + b);

                string edited = System.Text.RegularExpressions.Regex.Replace(original, @"(?m)^Preamp:\s*[+-]?[0-9.,]+\s*dB", "Preamp: -20 dB");
                if (edited == original) { Console.WriteLine("no Preamp line found in " + micConfig + " - skipped C/D"); return; }
                File.WriteAllText(micConfig, edited, new UTF8Encoding(false));
                Pump(3000, new Acc());                 // give Equalizer APO time to reload
                string c = Measure(true);
                Console.WriteLine("C) tone, Preamp -20 dB            : " + c);

                File.WriteAllBytes(micConfig, raw);
                Pump(3000, new Acc());
                Console.WriteLine("D) tone, config restored          : " + Measure(true));
                Console.WriteLine("E) noise floor, no tone (restored): " + Measure(false));
            }
            finally
            {
                if (started) { try { cc0.Stop(); rc.Stop(); } catch { } }
                if (!SameBytes(File.ReadAllBytes(micConfig), raw)) File.WriteAllBytes(micConfig, raw);
                mv.SetMute(origMute, ref Empty);
                mv.SetMasterVolumeLevel(origDb, ref Empty);
                Console.WriteLine("micMini.txt restored unchanged: " + SameBytes(File.ReadAllBytes(micConfig), raw));
            }
        }
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp
[MicVerify.Program]::Run($MicId, $SpeakerId, $MicConfig)
