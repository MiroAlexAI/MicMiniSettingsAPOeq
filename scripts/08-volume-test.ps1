# TEST: does the hardware volume/mute of the mic actually change the captured signal?
# Captures short noise-floor samples at several gain settings; audio is held in memory only
# (levels are computed and the buffers are discarded, nothing is written to disk).
# The original volume/mute state is restored in finally{}.
param(
    [string]$EndpointId = '{0.0.1.00000000}.{b69780fa-b021-4d10-9d3b-f37421741c95}',
    [int]$SecondsPerStep = 2
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$src = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

namespace MicDiag2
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

    public static class Program
    {
        static Guid IID_Vol = new Guid("5CDF2C82-841E-4546-9722-0CF74078229A");
        static Guid IID_Client = new Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2");
        static Guid IID_Capture = new Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317");
        static Guid Empty = Guid.Empty;
        static IntPtr FormatPtr;

        static string H(int hr) { return "0x" + hr.ToString("x8"); }

        // Captures for the given duration (mix format is 32-bit float mono) and returns RMS / peak in dBFS
        static string Measure(IMMDevice dev, int seconds)
        {
            object oc = null;
            Guid g = IID_Client;
            int hr = dev.Activate(ref g, 0x17, IntPtr.Zero, out oc);
            if (hr != 0 || oc == null) return "Activate(IAudioClient) failed " + H(hr);
            IAudioClient ac = (IAudioClient)oc;
            hr = ac.GetMixFormat(out FormatPtr);
            if (hr != 0) return "GetMixFormat failed " + H(hr);
            hr = ac.Initialize(0, 0, 2000000, 0, FormatPtr, ref Empty);
            if (hr != 0) return "Initialize failed " + H(hr);
            object o = null;
            hr = ac.GetService(ref IID_Capture, out o);
            if (hr != 0 || o == null) { ac.Reset(); return "GetService(IAudioCaptureClient) failed " + H(hr); }
            IAudioCaptureClient cc = (IAudioCaptureClient)o;
            double sum = 0, peak = 0; long frames = 0; int silentPackets = 0, packets = 0;
            hr = ac.Start();
            if (hr != 0) { ac.Reset(); return "Start failed " + H(hr); }
            try
            {
                DateTime until = DateTime.UtcNow.AddSeconds(seconds);
                while (DateTime.UtcNow < until)
                {
                    Thread.Sleep(100);
                    IntPtr data; uint n, flags; long pos, qpc;
                    int gr;
                    while ((gr = cc.GetBuffer(out data, out n, out flags, out pos, out qpc)) == 0)
                    {
                        packets++;
                        double local = 0;
                        for (uint i = 0; i < n && data != IntPtr.Zero; i++)
                        {
                            float v = (float)Marshal.PtrToStructure(new IntPtr(data.ToInt64() + i * 4), typeof(float));
                            double a = Math.Abs(v);
                            local += v * v;
                            if (a > peak) peak = a;
                        }
                        if (local == 0) silentPackets++;
                        sum += local; frames += n;
                        cc.ReleaseBuffer(n);
                    }
                    // AUDCLNT_S_BUFFER_EMPTY (0x08890001) is the normal "no packet yet" exit from the loop
                    if (gr != unchecked((int)0x08890001)) { return "GetBuffer failed " + H(gr); }
                }
            }
            finally { ac.Stop(); ac.Reset(); }
            if (frames == 0) return "no data";
            double rms = Math.Sqrt(sum / frames);
            return "rms=" + (rms > 0 ? (20 * Math.Log10(rms)).ToString("0.0") : "-inf") + " dBFS  peak=" + (peak > 0 ? (20 * Math.Log10(peak)).ToString("0.0") : "-inf")
                + " dBFS  frames=" + frames + " silentPackets=" + silentPackets + "/" + packets;
        }

        public static void Run(string id, int secondsPerStep)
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
            hr = ac.GetMixFormat(out FormatPtr);
            if (hr != 0) { Console.WriteLine("GetMixFormat failed " + H(hr)); return; }
            WAVEFORMATEX w = (WAVEFORMATEX)Marshal.PtrToStructure(FormatPtr, typeof(WAVEFORMATEX));
            Console.WriteLine("format: " + w.nChannels + " ch, " + w.nSamplesPerSec + " Hz, " + w.wBitsPerSample + "-bit, tag=" + w.wFormatTag.ToString("x4"));

            float origDb; bool origMute; float min, max, inc;
            vol.GetMasterVolumeLevel(out origDb); vol.GetMute(out origMute);
            vol.GetVolumeRange(out min, out max, out inc);
            Console.WriteLine("before: level=" + origDb.ToString("0.000") + " dB, mute=" + origMute + ", range=[" + min.ToString("0.000") + " .. " + max.ToString("0.000") + "] step=" + inc.ToString("0.000000") + " dB");
            try
            {
                float[] steps = { max, (min + max) / 2, min + (max - min) * 0.25f, min };
                foreach (float target in steps)
                {
                    hr = vol.SetMasterVolumeLevel(target, ref Empty);
                    float got; vol.GetMasterVolumeLevel(out got);
                    Thread.Sleep(800);
                    Console.WriteLine("set " + target.ToString("0.000") + " dB (hr=" + H(hr) + ") -> readback " + got.ToString("0.000") + " dB : " + Measure(dev, secondsPerStep));
                }
                if (!origMute)
                {
                    hr = vol.SetMute(true, ref Empty);
                    bool mute; vol.GetMute(out mute);
                    vol.SetMasterVolumeLevel(max, ref Empty);
                    Thread.Sleep(800);
                    Console.WriteLine("set MUTE=true at max gain (hr=" + H(hr) + ") -> readback " + mute + " : " + Measure(dev, secondsPerStep));
                    vol.SetMute(false, ref Empty);
                    vol.GetMute(out mute);
                    Console.WriteLine("set MUTE=false -> readback " + mute);
                }
                hr = vol.VolumeStepDown(ref Empty);
                float after; vol.GetMasterVolumeLevel(out after);
                Console.WriteLine("VolumeStepDown (hr=" + H(hr) + "): level now " + after.ToString("0.000") + " dB");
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
[MicDiag2.Program]::Run($EndpointId, $SecondsPerStep)
