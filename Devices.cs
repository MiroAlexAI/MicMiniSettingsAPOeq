using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.ServiceProcess;
using System.Text;
using System.Threading;

namespace MicMiniSettings
{
    // One recording endpoint of the system plus everything the app needs to process it with Equalizer APO
    internal sealed class DeviceInfo
    {
        public string EndpointId;      // "{0.0.1.00000000}.{guid}"
        public string Name;            // friendly name from the endpoint property store
        public Guid Guid;
        public string RegistryGuid;    // "{B69780FA-...}" as used in the MMDevices registry branch
        public string ChainFile;       // per-device chain file (Equalizer APO "Include:")

        public override string ToString() { return Name; }
    }

    internal static class Devices
    {
        public const string OriginalEndpointId = "{0.0.1.00000000}.{b69780fa-b021-4d10-9d3b-f37421741c95}";
        public const string ApoClsid = "{EACD2258-FCAC-4FF4-B36D-419E924A6D79}";
        internal static readonly PropertyKey FxPostMixKey = new PropertyKey(new Guid("d04e05a6-594b-4fb6-a80d-01af5eed7d1d"), 1);
        internal static readonly PropertyKey DisableSysFxKey = new PropertyKey(new Guid("1da5d803-d492-4edd-8c23-e0c0ffee7f0e"), 5);
        internal static readonly PropertyKey FriendlyNameKey = new PropertyKey(new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), 14);

        // ---------------------------------------------------------------- COM plumbing

        [StructLayout(LayoutKind.Sequential)]
        internal struct PropertyKey
        {
            public Guid fmtid;
            public uint pid;
            public PropertyKey(Guid fmtid, uint pid) { this.fmtid = fmtid; this.pid = pid; }
        }

        [StructLayout(LayoutKind.Explicit)]
        internal struct PropVariant
        {
            [FieldOffset(0)] public short vt;
            [FieldOffset(8)] public IntPtr pointer;     // VT_LPWSTR
            [FieldOffset(8)] public uint uintVal;       // VT_UI4
            [FieldOffset(16)] public long tail;         // PROPVARIANT is 24 bytes on x64 (DECIMAL in the union)
        }

        [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
        internal class MMDeviceEnumeratorCom { }

        [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        internal interface IMMDeviceEnumerator
        {
            [PreserveSig] int EnumAudioEndpoints(int dataFlow, uint stateMask, out IMMDeviceCollection devices);
            [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice device);
            [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IMMDevice device);
            [PreserveSig] int RegisterEndpointNotificationCallback(IntPtr client);
            [PreserveSig] int UnregisterEndpointNotificationCallback(IntPtr client);
        }

        [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        internal interface IMMDeviceCollection
        {
            [PreserveSig] int GetCount(out uint count);
            [PreserveSig] int Item(uint index, out IMMDevice device);
        }

        [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        internal interface IMMDevice
        {
            [PreserveSig] int Activate(ref Guid iid, uint clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object iface);
            [PreserveSig] int OpenPropertyStore(uint access, out IPropertyStore store);
            [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
            [PreserveSig] int GetState(out uint state);
        }

        [ComImport, Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        internal interface IPropertyStore
        {
            [PreserveSig] int GetCount(out uint count);
            [PreserveSig] int GetAt(uint index, out PropertyKey key);
            [PreserveSig] int GetValue(ref PropertyKey key, out PropVariant value);
            [PreserveSig] int SetValue(ref PropertyKey key, ref PropVariant value);
            [PreserveSig] int Commit();
        }

        // ---------------------------------------------------------------- registry writer
        // MMDevices keys grant Administrators only KEY_SET_VALUE; a raw RegSetValueEx is accepted there.

        internal static class RegFx
        {
            [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
            private static extern int RegOpenKeyEx(IntPtr key, string subKey, int options, int sam, out IntPtr result);
            [DllImport("advapi32.dll", CharSet = CharSet.Unicode)]
            private static extern int RegSetValueEx(IntPtr key, string valueName, int reserved, int type, byte[] data, int size);
            [DllImport("advapi32.dll")]
            private static extern int RegCloseKey(IntPtr key);
            private static readonly IntPtr HKLM = new IntPtr(unchecked((int)0x80000002));

            public static int SetString(string subKey, string name, string value)
            {
                IntPtr h;
                int err = RegOpenKeyEx(HKLM, subKey, 0, 0x0002, out h);          // KEY_SET_VALUE
                if (err != 0) return err;
                byte[] data = Encoding.Unicode.GetBytes(value + "\0");
                err = RegSetValueEx(h, name, 0, 1, data, data.Length);           // REG_SZ
                RegCloseKey(h);
                return err;
            }

            public static int SetDword(string subKey, string name, int value)
            {
                IntPtr h;
                int err = RegOpenKeyEx(HKLM, subKey, 0, 0x0002, out h);
                if (err != 0) return err;
                byte[] data = BitConverter.GetBytes(value);
                err = RegSetValueEx(h, name, 0, 4, data, data.Length);           // REG_DWORD
                RegCloseKey(h);
                return err;
            }
        }

        // ---------------------------------------------------------------- device list

        public static List<DeviceInfo> ListCapture()
        {
            List<DeviceInfo> list = new List<DeviceInfo>();
            IMMDeviceEnumerator en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
            try
            {
                IMMDeviceCollection coll;
                if (en.EnumAudioEndpoints(1, 1, out coll) != 0) return list;     // capture, ACTIVE only
                try
                {
                    uint n;
                    if (coll.GetCount(out n) != 0) return list;
                    for (uint i = 0; i < n; i++)
                    {
                        IMMDevice dev;
                        if (coll.Item(i, out dev) != 0) continue;
                        string id;
                        if (dev.GetId(out id) != 0) continue;
                        list.Add(FromEndpoint(id, PropertyString(dev, FriendlyNameKey)));
                    }
                }
                finally { Marshal.FinalReleaseComObject(coll); }
            }
            finally { Marshal.FinalReleaseComObject(en); }
            // the mic the app was originally built for stays at the top of the picker
            list.Sort(delegate(DeviceInfo a, DeviceInfo b) { return a.Guid == OriginalGuid() ? -1 : b.Guid == OriginalGuid() ? 1 : string.Compare(a.Name, b.Name); });
            return list;
        }

        public static DeviceInfo FromEndpoint(string endpointId, string name)
        {
            DeviceInfo d = new DeviceInfo();
            d.EndpointId = endpointId;
            int at = endpointId.LastIndexOf('.');
            d.Guid = new Guid(at >= 0 ? endpointId.Substring(at + 1) : endpointId);
            d.RegistryGuid = d.Guid.ToString("B").ToUpperInvariant();
            d.ChainFile = Path.Combine(Program.ConfigDirectory, d.Guid == OriginalGuid() ? "micMini.txt" : "chain-" + d.Guid.ToString("N").Substring(0, 12) + ".txt");
            d.Name = string.IsNullOrEmpty(name) ? "Микрофон " + d.Guid.ToString("N").Substring(0, 8) : name;
            return d;
        }

        private static Guid OriginalGuid() { return new Guid("b69780fa-b021-4d10-9d3b-f37421741c95"); }

        private static string PropertyString(IMMDevice dev, PropertyKey key)
        {
            try
            {
                IPropertyStore store;
                int hr = dev.OpenPropertyStore(0, out store);
                if (hr != 0) { LastStoreError = "OpenPropertyStore = 0x" + hr.ToString("x8"); return null; }
                try
                {
                    PropVariant v;
                    PropertyKey k = key;
                    hr = store.GetValue(ref k, out v);
                    if (hr != 0) { LastStoreError = "GetValue = 0x" + hr.ToString("x8"); return null; }
                    LastStoreError = "vt=" + v.vt;
                    if (v.vt == 31 && v.pointer != IntPtr.Zero) return Marshal.PtrToStringUni(v.pointer);
                    return null;
                }
                finally { Marshal.FinalReleaseComObject(store); }
            }
            catch (Exception ex) { LastStoreError = ex.Message; return null; }
        }

        internal static string LastStoreError;

        public static DeviceInfo Find(List<DeviceInfo> all, string idOrGuid)
        {
            if (string.IsNullOrEmpty(idOrGuid)) return null;
            foreach (DeviceInfo d in all)
            {
                if (string.Equals(d.EndpointId, idOrGuid, StringComparison.OrdinalIgnoreCase)) return d;
                if (d.EndpointId.EndsWith(idOrGuid, StringComparison.OrdinalIgnoreCase)) return d;
                if (string.Equals(d.Guid.ToString(), idOrGuid, StringComparison.OrdinalIgnoreCase)) return d;
            }
            return null;
        }

        // preferred: command line > persisted selection > the original mic > the first active one
        public static DeviceInfo Resolve(string preferredId)
        {
            List<DeviceInfo> all = ListCapture();
            DeviceInfo d = Find(all, preferredId);
            if (d == null) d = Find(all, LoadSelection());
            if (d == null) d = Find(all, OriginalEndpointId);
            if (d == null && all.Count > 0) d = all[0];
            return d;
        }

        // ---------------------------------------------------------------- selection persistence

        private static string SettingsFile
        {
            get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MicMiniSettings", "settings.txt"); }
        }

        public static void SaveSelection(DeviceInfo d)
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(SettingsFile));
                File.WriteAllText(SettingsFile, "endpoint=" + d.EndpointId + "\r\n");
            }
            catch (Exception) { }
        }

        public static string LoadSelection()
        {
            try
            {
                if (!File.Exists(SettingsFile)) return null;
                foreach (string line in File.ReadAllLines(SettingsFile))
                    if (line.StartsWith("endpoint=", StringComparison.OrdinalIgnoreCase)) return line.Substring(9).Trim();
            }
            catch (Exception) { }
            return null;
        }

        // ---------------------------------------------------------------- attaching the APO to an endpoint

        public static bool IsApRegistered(DeviceInfo d)
        {
            try
            {
                using (Microsoft.Win32.RegistryKey fx = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(FxPath(d.RegistryGuid)))
                {
                    object v = fx == null ? null : fx.GetValue("{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},1");
                    return v is string && string.Equals((string)v, ApoClsid, StringComparison.OrdinalIgnoreCase);
                }
            }
            catch (Exception) { return false; }
        }

        public static string FxPath(string registryGuid)
        {
            return "SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\MMDevices\\Audio\\Capture\\" + registryGuid + "\\FxProperties";
        }

        // Returns null on success, otherwise an error text. The chain file and the config.txt section must be
        // in place before calling (the caller does that), because the audio service reload happens inside.
        public static string AttachApo(DeviceInfo d)
        {
            string path = FxPath(d.RegistryGuid);
            int e1 = RegFx.SetString(path, "{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},1", ApoClsid);
            int e2 = RegFx.SetDword(path, "{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5", 0);
            if (e1 != 0 || e2 != 0 || !IsApRegistered(d))
            {
                // endpoint has no FxProperties key yet (Administrators may not create it): go through the
                // audio service by writing the endpoint property store instead
                string psError = AttachViaPropertyStore(d);
                if (!IsApRegistered(d))
                {
                    if (psError != null) return "property store: " + psError;
                    return "запись не подтвердилась (реестр: " + e1 + "/" + e2 + ")";
                }
            }
            return null;
        }

        private static string AttachViaPropertyStore(DeviceInfo d)
        {
            IMMDeviceEnumerator en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
            try
            {
                IMMDevice dev;
                int hr = en.GetDevice(d.EndpointId, out dev);
                if (hr != 0) return "GetDevice = 0x" + hr.ToString("x8");
                try
                {
                    IPropertyStore store;
                    hr = dev.OpenPropertyStore(2, out store);                     // STGM_READWRITE
                    if (hr != 0) return "OpenPropertyStore = 0x" + hr.ToString("x8");
                    try
                    {
                        PropVariant v = new PropVariant();
                        v.vt = 31;                                                // VT_LPWSTR
                        v.pointer = Marshal.StringToCoTaskMemUni(ApoClsid);
                        PropertyKey k = FxPostMixKey;
                        hr = store.SetValue(ref k, ref v);
                        Marshal.FreeCoTaskMem(v.pointer);
                        if (hr != 0) return "SetValue(FX) = 0x" + hr.ToString("x8");
                        PropVariant m = new PropVariant();
                        m.vt = 19;                                                // VT_UI4
                        m.uintVal = 0;
                        k = DisableSysFxKey;
                        hr = store.SetValue(ref k, ref m);
                        if (hr != 0) return "SetValue(SysFx) = 0x" + hr.ToString("x8");
                        hr = store.Commit();
                        if (hr != 0) return "Commit = 0x" + hr.ToString("x8");
                        return null;
                    }
                    finally { Marshal.FinalReleaseComObject(store); }
                }
                finally { Marshal.FinalReleaseComObject(dev); }
            }
            catch (Exception ex) { return ex.Message; }
            finally { Marshal.FinalReleaseComObject(en); }
        }

        // Restarts the audio engine so a fresh registration is picked up (~4 s, playback briefly interrupts)
        public static string RestartAudioService()
        {
            try
            {
                using (ServiceController sc = new ServiceController("Audiosrv"))
                {
                    if (sc.Status == ServiceControllerStatus.Running)
                    {
                        sc.Stop();
                        sc.WaitForStatus(ServiceControllerStatus.Stopped, TimeSpan.FromSeconds(10));
                    }
                    sc.Start();
                    sc.WaitForStatus(ServiceControllerStatus.Running, TimeSpan.FromSeconds(10));
                }
                Thread.Sleep(1500);
                return null;
            }
            catch (Exception ex) { return ex.Message; }
        }

        // ---------------------------------------------------------------- chain file and config.txt

        public static void EnsureChainFile(DeviceInfo d, string templateText)
        {
            if (File.Exists(d.ChainFile)) return;
            if (templateText == null) templateText = new MicChain().BuildTemplate();
            File.WriteAllText(d.ChainFile, templateText, new UTF8Encoding(false));
        }

        // adds "Device: {guid} / Include: <chain file>" unless the guid is already mentioned.
        // The Device pattern must contain ONLY the GUID: Equalizer APO requires every word of the pattern to
        // appear in "device name + connection name + GUID"; a full endpoint id ({0.0.1...}.{guid}) never
        // appears there, and Cyrillic device names are risky depending on how the parser reads the file.
        public static void EnsureConfigSection(DeviceInfo d, string configPath)
        {
            string text = File.Exists(configPath) ? File.ReadAllText(configPath, Encoding.UTF8) : "";
            if (text.IndexOf(d.Guid.ToString(), StringComparison.OrdinalIgnoreCase) >= 0) return;
            string section = "\r\n# --- " + d.Name + " ---\r\nDevice: {" + d.Guid.ToString() + "}\r\nInclude: " + Path.GetFileName(d.ChainFile) + "\r\n";
            File.WriteAllText(configPath, (text.EndsWith("\n") || text.Length == 0 ? text : text + "\r\n") + section, new UTF8Encoding(false));
        }
    }
}
