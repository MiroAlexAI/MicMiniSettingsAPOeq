[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
# Read-only CoreAudio query of capture endpoints: volume/hardware support, formats, properties.
# No stream is initialized or started.
$src = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

namespace MicDiag
{
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    public class MMDeviceEnumerator { }

    public enum EDataFlow { eRender = 0, eCapture = 1, eAll = 2 }
    public enum ERole { eConsole = 0, eMultimedia = 1, eCommunications = 2 }

    [StructLayout(LayoutKind.Sequential)]
    public struct PropertyKey { public Guid fmtid; public uint pid; }

    [StructLayout(LayoutKind.Sequential)]
    public struct WAVEFORMATEX { public ushort wFormatTag, nChannels; public uint nSamplesPerSec, nAvgBytesPerSec; public ushort nBlockAlign, wBitsPerSample, cbSize; }

    [StructLayout(LayoutKind.Explicit, Size = 24)]
    public struct PropVariant
    {
        [FieldOffset(0)] public ushort vt;
        [FieldOffset(8)] public IntPtr pointer;
        [FieldOffset(8)] public uint u32;
        [FieldOffset(8)] public int i32;
        [FieldOffset(8)] public ushort u16;
        [FieldOffset(8)] public ulong u64;
    }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDeviceEnumerator
    {
        [PreserveSig] int EnumAudioEndpoints(EDataFlow dataFlow, uint dwStateMask, out IMMDeviceCollection ppDevices);
        [PreserveSig] int GetDefaultAudioEndpoint(EDataFlow dataFlow, ERole role, out IMMDevice ppEndpoint);
        [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string pwstrId, out IMMDevice ppDevice);
        [PreserveSig] int RegisterEndpointNotificationCallback(IntPtr pClient);
        [PreserveSig] int UnregisterEndpointNotificationCallback(IntPtr pClient);
    }

    [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDeviceCollection
    {
        [PreserveSig] int GetCount(out uint pcDevices);
        [PreserveSig] int Item(uint nDevice, out IMMDevice ppDevice);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDevice
    {
        [PreserveSig] int Activate(ref Guid iid, uint dwClsCtx, IntPtr pActivationParams, [MarshalAs(UnmanagedType.IUnknown)] out object ppInterface);
        [PreserveSig] int OpenPropertyStore(uint stgmAccess, out IPropertyStore ppProperties);
        [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string ppstrId);
        [PreserveSig] int GetState(out uint pdwState);
    }

    [ComImport, Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IPropertyStore
    {
        [PreserveSig] int GetCount(out uint cProps);
        [PreserveSig] int GetAt(uint iProp, out PropertyKey pkey);
        [PreserveSig] int GetValue(ref PropertyKey key, out PropVariant pv);
        [PreserveSig] int SetValue(ref PropertyKey key, ref PropVariant propvar);
        [PreserveSig] int Commit();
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

    public static class Program
    {
        static readonly Guid IID_AudioEndpointVolume = new Guid("5CDF2C82-841E-4546-9722-0CF74078229A");
        static readonly Guid IID_AudioClient = new Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2");

        static string KeyName(PropertyKey k)
        {
            string g = k.fmtid.ToString("B").ToLower();
            string p = "{" + g + "}," + k.pid;
            if (g == "{a45c254e-df1c-4efd-8020-67d146a850e0}") { if (k.pid == 2) return p + " PKEY_Device_DeviceDesc"; if (k.pid == 4) return p + " PKEY_Device_Manufacturer"; if (k.pid == 14) return p + " PKEY_Device_FriendlyName"; }
            if (g == "{78c34fc8-104a-4aca-9ea4-524d52296b29}" && k.pid == 256) return p + " PKEY_Device_InstanceId";
            if (g == "{026e516e-b814-414b-83cd-856d6fef4822}" && k.pid == 2) return p + " PKEY_DeviceInterface_FriendlyName";
            if (g == "{1da5d803-d492-4edd-8c23-e0c0ffee7f0e0}") return p;
            if (g == "{1da5d803-d492-4edd-8c23-e0c0ffee7f0e}")
            {
                string[] n = { "PKEY_AudioEndpoint_FormFactor", "PKEY_AudioEndpoint_ControlPanelPageProvider", "PKEY_AudioEndpoint_Supports_EventDrivenMode", "PKEY_AudioEndpoint_FullRangeSpeakers", "PKEY_AudioEndpoint_Supports_ControlPanel", "PKEY_AudioEndpoint_Disable_SysFx", "PKEY_AudioEndpoint_Association" };
                if (k.pid < n.Length) return p + " " + n[k.pid];
            }
            if (g == "{f19f064d-082c-4e27-bc73-6882a1bb8e4c}") { if (k.pid == 0) return p + " PKEY_AudioEngine_DeviceFormat"; if (k.pid == 5) return p + " PKEY_AudioEngine_OEMFormat"; }
            return p;
        }

        public static string FmtName(IntPtr p)
        {
            WAVEFORMATEX w = (WAVEFORMATEX)Marshal.PtrToStructure(p, typeof(WAVEFORMATEX));
            string s = w.nChannels + " ch, " + w.nSamplesPerSec + " Hz, " + w.wBitsPerSample + "-bit";
            if (w.wFormatTag == 0xFFFE && w.cbSize >= 22)
            {
                int valid = Marshal.ReadInt16(p, 18);
                uint mask = unchecked((uint)Marshal.ReadInt32(p, 20));
                Guid sub = (Guid)Marshal.PtrToStructure(new IntPtr(p.ToInt64() + 24), typeof(Guid));
                s += " (extensible, validBits=" + valid + ", channelMask=0x" + mask.ToString("x") + ", subformat=" + sub + ")";
            }
            else s += " (tag 0x" + w.wFormatTag.ToString("x4") + ", cbSize=" + w.cbSize + ")";
            return s;
        }

        static IntPtr MakeFormat(int ch, int rate, int bits, bool ext)
        {
            int size = ext ? 40 : 18;
            IntPtr p = Marshal.AllocHGlobal(size);
            for (int i = 0; i < size; i++) Marshal.WriteByte(p, i, 0);
            Marshal.WriteInt16(p, 0, (short)(ext ? 0xFFFE : 1));
            Marshal.WriteInt16(p, 2, (short)ch);
            Marshal.WriteInt32(p, 4, rate);
            Marshal.WriteInt32(p, 8, rate * ch * bits / 8);
            Marshal.WriteInt16(p, 12, (short)(ch * bits / 8));
            Marshal.WriteInt16(p, 14, (short)bits);
            if (ext)
            {
                Marshal.WriteInt16(p, 16, 22);
                Marshal.WriteInt16(p, 18, (short)bits);
                int mask = ch == 1 ? 0x4 : (ch == 2 ? 0x3 : 0);
                Marshal.WriteInt32(p, 20, mask);
                byte[] g = new Guid("00000001-0000-0010-8000-00aa00389b71").ToByteArray();
                Marshal.Copy(g, 0, new IntPtr(p.ToInt64() + 24), 16);
            }
            return p;
        }

        // 0 = exact, 1 = only closest match, -1 = not supported
        static int TryFormat(IAudioClient ac, int mode, int ch, int rate, int bits, out string closest)
        {
            closest = null;
            int best = -1;
            foreach (bool ext in new bool[] { false, true })
            {
                IntPtr f = MakeFormat(ch, rate, bits, ext);
                IntPtr m = IntPtr.Zero;
                int hr;
                try { hr = ac.IsFormatSupported(mode, f, out m); }
                finally { Marshal.FreeHGlobal(f); }
                if (hr == 0) return 0;
                if (hr == 1)
                {
                    if (best < 0) best = 1;
                    if (m != IntPtr.Zero && closest == null)
                    {
                        closest = FmtName(m);
                        Marshal.FreeCoTaskMem(m);
                    }
                }
            }
            return best;
        }

        static string Variant(ref PropVariant pv, IntPtr raw)
        {
            switch (pv.vt)
            {
                case 31: return "\"" + (pv.pointer == IntPtr.Zero ? "" : Marshal.PtrToStringUni(pv.pointer)) + "\"";
                case 0: return "(empty)";
                case 3: return pv.i32.ToString();
                case 19: return pv.u32.ToString();
                case 21: return pv.u64.ToString();
                case 11: return (pv.u16 != 0) ? "true" : "false";
                case 72: return ((Guid)Marshal.PtrToStructure(raw + 8, typeof(Guid))).ToString();
                case 65:
                    {
                        int cb = Marshal.ReadInt32(raw, 8);
                        IntPtr pb = Marshal.ReadIntPtr(raw, IntPtr.Size == 8 ? 16 : 12);
                        if (cb <= 0 || cb > 4096) return "blob(" + cb + ")";
                        byte[] b = new byte[cb]; Marshal.Copy(pb, b, 0, cb);
                        StringBuilder sb = new StringBuilder("blob(" + cb + ") ");
                        for (int i = 0; i < cb; i++) sb.Append(b[i].ToString("x2"));
                        if (cb >= 18)
                        {
                            IntPtr t = Marshal.AllocHGlobal(cb);
                            try { Marshal.Copy(b, 0, t, cb); sb.Append(" = ").Append(FmtName(t)); }
                            finally { Marshal.FreeHGlobal(t); }
                        }
                        return sb.ToString();
                    }
                default: return "vt=" + pv.vt + " u64=" + pv.u64;
            }
        }

        public static void Run()
        {
            IMMDeviceEnumerator en = (IMMDeviceEnumerator)new MMDeviceEnumerator();
            Dictionary<string, string> defaults = new Dictionary<string, string>();
            foreach (ERole r in new ERole[] { ERole.eConsole, ERole.eMultimedia, ERole.eCommunications })
            {
                IMMDevice d; Guid empty = Guid.Empty;
                if (en.GetDefaultAudioEndpoint(EDataFlow.eCapture, r, out d) == 0 && d != null)
                {
                    string id; d.GetId(out id);
                    string prev; defaults.TryGetValue(id, out prev);
                    defaults[id] = (prev == null ? "" : prev + "+") + r.ToString().Replace("e", "");
                }
            }
            foreach (KeyValuePair<string, string> kv in defaults) Console.WriteLine("DEFAULT capture (" + kv.Value + "): " + kv.Key);

            IMMDeviceCollection col;
            int hr = en.EnumAudioEndpoints(EDataFlow.eCapture, 0xF, out col);
            if (hr != 0) { Console.WriteLine("EnumAudioEndpoints failed 0x" + hr.ToString("x8")); return; }
            uint n; col.GetCount(out n);
            Console.WriteLine("capture endpoints (all states): " + n);
            for (uint i = 0; i < n; i++)
            {
                IMMDevice dev; col.Item(i, out dev);
                string id; dev.GetId(out id);
                uint state; dev.GetState(out state);
                Console.WriteLine();
                Console.WriteLine("=== [" + i + "] " + id + " ===");
                Console.WriteLine("  state: " + state + (state == 1 ? " (ACTIVE)" : state == 2 ? " (DISABLED)" : state == 4 ? " (NOTPRESENT)" : state == 8 ? " (UNPLUGGED)" : ""));
                string def; Console.WriteLine("  default for roles: " + (defaults.TryGetValue(id, out def) ? def : "(none)"));

                object o;
                Guid iid = IID_AudioEndpointVolume;
                hr = dev.Activate(ref iid, 0x17, IntPtr.Zero, out o);
                if (hr != 0) Console.WriteLine("  IAudioEndpointVolume: activate failed 0x" + hr.ToString("x8"));
                else
                {
                    IAudioEndpointVolume v = (IAudioEndpointVolume)o;
                    uint ch, hw, step, steps; float db, scalar, min, max, inc; bool mute;
                    int h1 = v.GetChannelCount(out ch);
                    int h2 = v.GetMute(out mute);
                    int h3 = v.GetMasterVolumeLevel(out db);
                    int h4 = v.GetMasterVolumeLevelScalar(out scalar);
                    int h5 = v.QueryHardwareSupport(out hw);
                    int h6 = v.GetVolumeRange(out min, out max, out inc);
                    int h7 = v.GetVolumeStepInfo(out step, out steps);
                    Console.WriteLine("  endpoint volume: channels=" + ch + " mute=" + mute + " (hr=0x" + h2.ToString("x8") + ") level=" + db.ToString("0.00") + " dB / " + scalar.ToString("0.000")
                        + " (hr=0x" + h3.ToString("x8") + ") range=[" + min.ToString("0.00") + " .. " + max.ToString("0.00") + "] step=" + inc.ToString("0.00") + " dB (hr=0x" + h6.ToString("x8") + ") steps=" + steps + " (hr=0x" + h7.ToString("x8") + ")");
                    string flags = "";
                    if ((hw & 1) != 0) flags += "VOLUME ";
                    if ((hw & 2) != 0) flags += "MUTE ";
                    if ((hw & 4) != 0) flags += "METER ";
                    Console.WriteLine("  hardware support mask=0x" + hw.ToString("x") + " (hr=0x" + h5.ToString("x8") + ") => " + (flags == "" ? "(no hardware volume/mute/meter)" : flags));
                }

                iid = IID_AudioClient;
                hr = dev.Activate(ref iid, 0x17, IntPtr.Zero, out o);
                if (hr != 0) { Console.WriteLine("  IAudioClient: activate failed 0x" + hr.ToString("x8")); continue; }
                IAudioClient ac = (IAudioClient)o;
                IntPtr fmt;
                hr = ac.GetMixFormat(out fmt);
                if (hr == 0) { Console.WriteLine("  mix format: " + FmtName(fmt)); Marshal.FreeCoTaskMem(fmt); } else Console.WriteLine("  GetMixFormat failed 0x" + hr.ToString("x8"));
                long d1, d2;
                hr = ac.GetDevicePeriod(out d1, out d2);
                if (hr == 0) Console.WriteLine("  device period: default=" + (d1 / 10000.0).ToString("0.0") + " ms, minimum=" + (d2 / 10000.0).ToString("0.0") + " ms");

                int[] rates = { 8000, 11025, 16000, 22050, 24000, 32000, 44100, 48000, 88200, 96000, 176400, 192000 };
                int[] bitss = { 16, 24, 32 };
                int[] chans = { 1, 2, 4 };
                Console.WriteLine("  formats (Y = exact in shared+exclusive, s = exact in shared only, e = exact in exclusive only, - = not exact):");
                Console.Write("  ch/bits");
                foreach (int r in rates) Console.Write(" " + r.ToString().PadLeft(7));
                Console.WriteLine();
                foreach (int c in chans) foreach (int b in bitss)
                {
                    Console.Write("  " + c + "/" + b.ToString().PadRight(4));
                    foreach (int r in rates)
                    {
                        string c1, c2;
                        int a = TryFormat(ac, 0, c, r, b, out c1);
                        int e = TryFormat(ac, 1, c, r, b, out c2);
                        string sym = a == 0 && e == 0 ? "Y" : a == 0 ? "s" : e == 0 ? "e" : "-";
                        Console.Write(" " + sym.PadLeft(7));
                        if (sym == "-" && (c2 != null || c1 != null)) Console.Write("[" + (c2 ?? c1) + "]");
                    }
                    Console.WriteLine();
                }

                IPropertyStore ps;
                hr = dev.OpenPropertyStore(0, out ps);
                if (hr != 0) { Console.WriteLine("  OpenPropertyStore failed 0x" + hr.ToString("x8")); continue; }
                uint cnt; ps.GetCount(out cnt);
                Console.WriteLine("  properties (" + cnt + "):");
                for (uint q = 0; q < cnt; q++)
                {
                    PropertyKey k; ps.GetAt(q, out k);
                    PropVariant pv; ps.GetValue(ref k, out pv);
                    GCHandle h = GCHandle.Alloc(pv, GCHandleType.Pinned);
                    try { Console.WriteLine("    " + KeyName(k).PadRight(110) + " = " + Variant(ref pv, h.AddrOfPinnedObject())); }
                    finally { h.Free(); }
                }
            }
        }
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp
[MicDiag.Program]::Run()
