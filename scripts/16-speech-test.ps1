# TEST WITH SPEECH: does the hardware gain of the mic change the level of a real voice signal?
# One continuous capture (~2 * (0.4 + WindowSec) s per cycle); gain alternates max / min each window.
# Audio is held in memory only (RMS/peak are computed, buffers discarded, nothing written to disk).
# The original volume/mute state is restored in finally{}.
param(
    [string]$EndpointId = '{0.0.1.00000000}.{b69780fa-b021-4d10-9d3b-f37421741c95}',
    [int]$Cycles = 4,
    [int]$WindowSec = 3
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$src = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

namespace MicDiag3
{
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    public class MMDeviceEnumerator { }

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

    // IAudioCaptureClient = {C8ADBD64-E71E-48A0-A4DE-185C395CD317} (verified against audioses.dll)
    [ComImport, Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IAudioCaptureClient
    {
        [PreserveSig] int GetBuffer(out IntPtr pData, out uint pNumFramesAvailable, out uint pdwFlags, out long pu64DevicePosition, out long pu64QPCPosition);
        [PreserveSig] int ReleaseBuffer(uint pNumFramesRead);
        [PreserveSig] int GetNextPacketSize(out uint pNumFramesInNextPacket);
    }

    public static class Program
    {
        static Guid IID_Vol = new Guid("5CDF2C82-841E-4546-9722-0CF74078229A");
        static Guid IID_Client = new Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2");
        static Guid IID_Capture = new Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317");
        static Guid Empty = Guid.Empty;
        static string H(int hr) { return "0x" + hr.ToString("x8"); }

        class Acc { public double sum; public double peak; public long frames; }

        // Drains the capture client for the given duration and accumulates sum of squares / peak
        static int Drain(IAudioCaptureClient cc, int ms, Acc a)
        {
            DateTime until = DateTime.UtcNow.AddMilliseconds(ms);
            while (DateTime.UtcNow < until)
            {
                Thread.Sleep(50);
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
                if (gr != unchecked((int)0x08890001)) return gr;
            }
            return 0;
        }

        static string Db(double x) { return x > 0 ? (20 * Math.Log10(x)).ToString("0.0") : "-inf"; }

        // RMS of all windows together (power mean of per-window RMS values)
        static double Mean(List<double> l) { double s = 0; foreach (double x in l) s += x * x; return l.Count > 0 ? Math.Sqrt(s / l.Count) : 0; }

        public static void Run(string id, int cycles, int windowSec)
        {
            IMMDeviceEnumerator en = (IMMDeviceEnumerator)new MMDeviceEnumerator();
            IMMDevice dev;
            int hr = en.GetDevice(id, out dev);
            if (hr != 0) { Console.WriteLine("GetDevice failed " + H(hr)); return; }
            object ov = null, oc = null;
            Guid g = IID_Vol; hr = dev.Activate(ref g, 0x17, IntPtr.Zero, out ov);
            if (hr != 0) { Console.WriteLine("IAudioEndpointVolume activate failed " + H(hr)); return; }
            g = IID_Client; hr = dev.Activate(ref g, 0x17, IntPtr.Zero, out oc);
            if (hr != 0) { Console.WriteLine("IAudioClient activate failed " + H(hr)); return; }
            IAudioEndpointVolume vol = (IAudioEndpointVolume)ov;
            IAudioClient ac = (IAudioClient)oc;

            float origDb; bool origMute; float min, max, inc;
            vol.GetMasterVolumeLevel(out origDb); vol.GetMute(out origMute);
            vol.GetVolumeRange(out min, out max, out inc);
            Console.WriteLine("before: level=" + origDb.ToString("0.000") + " dB, mute=" + origMute + ", range=[" + min.ToString("0.000") + " .. " + max.ToString("0.000") + "] dB");
            try
            {
                vol.SetMute(false, ref Empty);
                vol.SetMasterVolumeLevel(max, ref Empty);
                IntPtr fmt;
                hr = ac.GetMixFormat(out fmt);
                if (hr != 0) { Console.WriteLine("GetMixFormat failed " + H(hr)); return; }
                hr = ac.Initialize(0, 0, 1000000, 0, fmt, ref Empty);
                if (hr != 0) { Console.WriteLine("Initialize failed " + H(hr)); return; }
                object o = null;
                hr = ac.GetService(ref IID_Capture, out o);
                if (hr != 0 || o == null) { Console.WriteLine("GetService(IAudioCaptureClient) failed " + H(hr)); return; }
                IAudioCaptureClient cc = (IAudioCaptureClient)o;
                hr = ac.Start();
                if (hr != 0) { Console.WriteLine("Start failed " + H(hr)); return; }
                try
                {
                    Console.WriteLine("SPEAK NOW: " + (cycles * 2 * (windowSec + 1)) + " seconds total (gain alternates " + max.ToString("0.0") + " / " + min.ToString("0.0") + " dB every " + windowSec + " s)");
                    List<double> hi = new List<double>(), lo = new List<double>();
                    for (int c = 0; c < cycles; c++)
                    {
                        foreach (float target in new float[] { max, min })
                        {
                            vol.SetMasterVolumeLevel(target, ref Empty);
                            Drain(cc, 600, new Acc());          // settle time, discarded
                            Acc a = new Acc();
                            hr = Drain(cc, windowSec * 1000, a);
                            if (hr != 0) { Console.WriteLine("GetBuffer failed " + H(hr)); return; }
                            double rms = a.frames > 0 ? Math.Sqrt(a.sum / a.frames) : 0;
                            (target == max ? hi : lo).Add(rms);
                            Console.WriteLine("  gain " + target.ToString("0.000").PadLeft(7) + " dB : rms=" + Db(rms).PadLeft(6) + " dBFS  peak=" + Db(a.peak).PadLeft(6) + " dBFS  frames=" + a.frames);
                        }
                    }
                    double mh = Mean(hi), ml = Mean(lo);
                    Console.WriteLine("RESULT: mean RMS at max gain = " + Db(mh) + " dBFS, at min gain = " + Db(ml) + " dBFS, difference = "
                        + (mh > 0 && ml > 0 ? (20 * Math.Log10(mh / ml)).ToString("0.0") : "n/a") + " dB");
                }
                finally { ac.Stop(); }
            }
            finally
            {
                vol.SetMute(origMute, ref Empty);
                vol.SetMasterVolumeLevel(origDb, ref Empty);
                float f; bool m; vol.GetMasterVolumeLevel(out f); vol.GetMute(out m);
                Console.WriteLine("after: level=" + f.ToString("0.000") + " dB, mute=" + m + "  (restored to original: " + (Math.Abs(f - origDb) < 0.01f && m == origMute) + ")");
            }
        }
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp
[MicDiag3.Program]::Run($EndpointId, $Cycles, $WindowSec)
