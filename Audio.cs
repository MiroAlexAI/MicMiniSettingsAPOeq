using System;
using System.Runtime.InteropServices;

namespace MicMiniSettings
{
    internal static class AudioGuids
    {
        // Interface ids verified against audioses.dll / mmdevapi.dll on this machine (2026-11-26)
        public static readonly Guid ClsidDeviceEnumerator = new Guid("BCDE0395-E52F-467C-8E3D-C4579291692E");
        public static readonly Guid IidDeviceEnumerator = new Guid("A95664D2-9614-4F35-A746-DE8DB63617E6");
        public static readonly Guid IidEndpointVolume = new Guid("5CDF2C82-841E-4546-9722-0CF74078229A");
        public static readonly Guid IidAudioClient = new Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2");
        public static readonly Guid IidCaptureClient = new Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317");
    }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IMMDeviceEnumerator
    {
        [PreserveSig] int EnumAudioEndpoints(int dataFlow, uint stateMask, out IntPtr devices);
        [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IntPtr endpoint);
        [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IMMDevice device);
        [PreserveSig] int RegisterEndpointNotificationCallback(IntPtr client);
        [PreserveSig] int UnregisterEndpointNotificationCallback(IntPtr client);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IMMDevice
    {
        [PreserveSig] int Activate(ref Guid iid, uint clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object iface);
        [PreserveSig] int OpenPropertyStore(uint access, out IntPtr properties);
        [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
        [PreserveSig] int GetState(out uint state);
    }

    [ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IAudioEndpointVolume
    {
        [PreserveSig] int RegisterControlChangeNotify(IntPtr notify);
        [PreserveSig] int UnregisterControlChangeNotify(IntPtr notify);
        [PreserveSig] int GetChannelCount(out uint count);
        [PreserveSig] int SetMasterVolumeLevel(float levelDb, ref Guid eventContext);
        [PreserveSig] int SetMasterVolumeLevelScalar(float level, ref Guid eventContext);
        [PreserveSig] int GetMasterVolumeLevel(out float levelDb);
        [PreserveSig] int GetMasterVolumeLevelScalar(out float level);
        [PreserveSig] int SetChannelVolumeLevel(uint channel, float levelDb, ref Guid eventContext);
        [PreserveSig] int SetChannelVolumeLevelScalar(uint channel, float level, ref Guid eventContext);
        [PreserveSig] int GetChannelVolumeLevel(uint channel, out float levelDb);
        [PreserveSig] int GetChannelVolumeLevelScalar(uint channel, out float level);
        [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, ref Guid eventContext);
        [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool mute);
        [PreserveSig] int GetVolumeStepInfo(out uint step, out uint stepCount);
        [PreserveSig] int VolumeStepUp(ref Guid eventContext);
        [PreserveSig] int VolumeStepDown(ref Guid eventContext);
        [PreserveSig] int QueryHardwareSupport(out uint mask);
        [PreserveSig] int GetVolumeRange(out float minDb, out float maxDb, out float incrementDb);
    }

    [ComImport, Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IAudioClient
    {
        [PreserveSig] int Initialize(int shareMode, int streamFlags, long bufferDuration, long periodicity, IntPtr format, ref Guid sessionGuid);
        [PreserveSig] int GetBufferSize(out uint size);
        [PreserveSig] int GetStreamLatency(out long latency);
        [PreserveSig] int GetCurrentPadding(out uint padding);
        [PreserveSig] int IsFormatSupported(int shareMode, IntPtr format, out IntPtr closestMatch);
        [PreserveSig] int GetMixFormat(out IntPtr format);
        [PreserveSig] int GetDevicePeriod(out long defaultPeriod, out long minimumPeriod);
        [PreserveSig] int Start();
        [PreserveSig] int Stop();
        [PreserveSig] int Reset();
        [PreserveSig] int SetEventHandle(IntPtr handle);
        [PreserveSig] int GetService(ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object service);
    }

    [ComImport, Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IAudioCaptureClient
    {
        [PreserveSig] int GetBuffer(out IntPtr data, out uint frames, out uint flags, out long devicePosition, out long qpcPosition);
        [PreserveSig] int ReleaseBuffer(uint frames);
        [PreserveSig] int GetNextPacketSize(out uint frames);
    }

    internal static class MicMute
    {
        public static string LastError;

        public static bool? Get(string endpointId)
        {
            IAudioEndpointVolume v = OpenVolume(endpointId);
            if (v == null) return null;
            try
            {
                bool mute;
                int hr = v.GetMute(out mute);
                if (hr != 0) { LastError = "0x" + hr.ToString("x8"); return null; }
                return mute;
            }
            finally { Marshal.FinalReleaseComObject(v); }
        }

        // The microphone's hardware mute (the only hardware control that really works on these mics)
        public static bool Set(string endpointId, bool mute)
        {
            IAudioEndpointVolume v = OpenVolume(endpointId);
            if (v == null) return false;
            try
            {
                Guid empty = Guid.Empty;
                int hr = v.SetMute(mute, ref empty);
                LastError = hr == 0 ? null : "0x" + hr.ToString("x8");
                return hr == 0;
            }
            finally { Marshal.FinalReleaseComObject(v); }
        }

        private static IAudioEndpointVolume OpenVolume(string endpointId)
        {
            try
            {
                IMMDevice dev;
                int hr = GetDevice(endpointId, out dev);
                if (hr != 0) { LastError = hr == unchecked((int)0x80070490) ? "микрофон не подключён" : "0x" + hr.ToString("x8"); return null; }
                Guid iid = AudioGuids.IidEndpointVolume;
                object o;
                hr = dev.Activate(ref iid, 0x17, IntPtr.Zero, out o);
                if (hr != 0 || o == null) { LastError = "0x" + hr.ToString("x8"); return null; }
                return (IAudioEndpointVolume)o;
            }
            catch (Exception ex) { LastError = ex.Message; return null; }
        }

        private static int GetDevice(string endpointId, out IMMDevice device)
        {
            object o = Activator.CreateInstance(Type.GetTypeFromCLSID(AudioGuids.ClsidDeviceEnumerator, true));
            IMMDeviceEnumerator en = (IMMDeviceEnumerator)o;
            try { return en.GetDevice(endpointId, out device); }
            finally { Marshal.FinalReleaseComObject(en); }
        }
    }

    // Shared-mode capture used only for the level meter: shows what applications receive after processing.
    internal sealed class MicCapture : IDisposable
    {
        private const int BufferEmpty = unchecked((int)0x08890001);
        private readonly string _endpointId;
        private IAudioClient _client;
        private IAudioCaptureClient _capture;
        private int _channels;
        private float[] _buffer = new float[8192];
        public string LastError;

        public bool IsOpen { get { return _capture != null; } }

        public MicCapture(string endpointId) { _endpointId = endpointId; }

        public bool TryOpen()
        {
            Close();
            try
            {
                object o = Activator.CreateInstance(Type.GetTypeFromCLSID(AudioGuids.ClsidDeviceEnumerator, true));
                IMMDeviceEnumerator en = (IMMDeviceEnumerator)o;
                IMMDevice dev;
                try { Marshal.ThrowExceptionForHR(en.GetDevice(_endpointId, out dev)); }
                finally { Marshal.FinalReleaseComObject(en); }

                Guid iid = AudioGuids.IidAudioClient;
                object oc;
                int hr = dev.Activate(ref iid, 0x17, IntPtr.Zero, out oc);
                if (hr != 0 || oc == null) { LastError = Describe(hr); return false; }
                _client = (IAudioClient)oc;

                IntPtr format;
                hr = _client.GetMixFormat(out format);
                if (hr != 0) { LastError = Describe(hr); return false; }
                _channels = Marshal.ReadInt16(format, 2);
                if (Marshal.ReadInt16(format, 14) != 32 || _channels < 1) { LastError = "неожиданный формат микрофона"; return false; }

                Guid empty = Guid.Empty;
                hr = _client.Initialize(0, 0, 10000000, 0, format, ref empty);
                if (hr != 0) { LastError = Describe(hr); Close(); return false; }

                Guid iid2 = AudioGuids.IidCaptureClient;
                object occ;
                hr = _client.GetService(ref iid2, out occ);
                if (hr != 0 || occ == null) { LastError = Describe(hr); Close(); return false; }
                _capture = (IAudioCaptureClient)occ;

                hr = _client.Start();
                if (hr != 0) { LastError = Describe(hr); Close(); return false; }
                LastError = null;
                return true;
            }
            catch (Exception ex) { LastError = ex.Message; Close(); return false; }
        }

        // Peak (0..1) of the samples that arrived since the previous call; negative when the stream has broken.
        public float Poll()
        {
            if (_capture == null) return -1;
            float peak = 0;
            IntPtr data; uint frames, flags; long pos, qpc; int hr;
            while ((hr = _capture.GetBuffer(out data, out frames, out flags, out pos, out qpc)) == 0)
            {
                int count = (int)(frames * _channels);
                if (count > 0 && data != IntPtr.Zero)
                {
                    if (count > _buffer.Length) _buffer = new float[count];
                    Marshal.Copy(data, _buffer, 0, count);
                    for (int i = 0; i < count; i++) { float a = Math.Abs(_buffer[i]); if (a > peak) peak = a; }
                }
                _capture.ReleaseBuffer(frames);
            }
            if (hr != 0 && hr != BufferEmpty)
            {
                Close();
                LastError = "поток микрофона прерван (0x" + hr.ToString("x8") + ")";
                return -1;
            }
            return peak;
        }

        public void Close()
        {
            if (_client != null) { try { _client.Stop(); } catch (Exception) { } Marshal.FinalReleaseComObject(_client); _client = null; }
            if (_capture != null) { Marshal.FinalReleaseComObject(_capture); _capture = null; }
        }

        public void Dispose() { Close(); }

        private static string Describe(int hr)
        {
            if (hr == unchecked((int)0x8889000A)) return "микрофон занят другим приложением в эксклюзивном режиме";
            if (hr == unchecked((int)0x80070005)) return "нет доступа к микрофону (проверьте разрешение на микрофон в Параметрах Windows)";
            if (hr == unchecked((int)0x88890004)) return "микрофон отключился";
            return "ошибка 0x" + hr.ToString("x8");
        }
    }
}
