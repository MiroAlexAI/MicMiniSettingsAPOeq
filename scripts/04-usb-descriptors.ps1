[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
# Read-only dump of USB descriptors (via hub IOCTLs, device driver untouched) + HID caps
$src = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

public static class UsbDump
{
    [StructLayout(LayoutKind.Sequential)]
    public struct IFDATA { public int cbSize; public Guid ClassGuid; public int Flags; public IntPtr Reserved; }

    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    public struct DEVDESC
    {
        public byte bLength, bDescriptorType; public ushort bcdUSB;
        public byte bDeviceClass, bDeviceSubClass, bDeviceProtocol, bMaxPacketSize0;
        public ushort idVendor, idProduct, bcdDevice;
        public byte iManufacturer, iProduct, iSerialNumber, bNumConfigurations;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    public struct CONNINFO
    {
        public uint ConnectionIndex; public DEVDESC dev;
        public byte CurrentConfigurationValue, Speed, DeviceIsHub; public ushort DeviceAddress; public uint NumberOfOpenPipes, ConnectionStatus;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    public struct PIPEINFO { public byte bLength, bDescriptorType, bEndpointAddress, bmAttributes; public ushort wMaxPacketSize; public byte bInterval; public uint ScheduleOffset; }

    [StructLayout(LayoutKind.Sequential)]
    public struct HDCAPS
    {
        public ushort Usage, UsagePage, InputReportByteLength, OutputReportByteLength, FeatureReportByteLength;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 17)] public ushort[] Reserved;
        public ushort NumberLinkCollectionNodes, NumberInputButtonCaps, NumberInputValueCaps, NumberInputDataIndices,
            NumberOutputButtonCaps, NumberOutputValueCaps, NumberOutputDataIndices, NumberFeatureButtonCaps, NumberFeatureValueCaps, NumberFeatureDataIndices;
    }

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr sec, uint disp, uint flags, IntPtr tmpl);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool DeviceIoControl(SafeFileHandle h, uint code, IntPtr inBuf, int inSize, IntPtr outBuf, int outSize, out int ret, IntPtr ov);
    [DllImport("setupapi.dll", SetLastError = true)]
    static extern IntPtr SetupDiGetClassDevs(ref Guid guid, IntPtr enumerator, IntPtr hwnd, uint flags);
    [DllImport("setupapi.dll", SetLastError = true)]
    static extern bool SetupDiEnumDeviceInterfaces(IntPtr devInfo, IntPtr devInfoData, ref Guid guid, uint index, ref IFDATA data);
    [DllImport("setupapi.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr devInfo, ref IFDATA ifData, IntPtr detail, int size, out int required, IntPtr devInfoData);
    [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr h);
    [DllImport("hid.dll", SetLastError = true)] static extern bool HidD_GetPreparsedData(SafeFileHandle h, out IntPtr pp);
    [DllImport("hid.dll")] static extern bool HidD_FreePreparsedData(IntPtr p);
    [DllImport("hid.dll")] static extern int HidP_GetCaps(IntPtr p, out HDCAPS caps);

    // CTL_CODE(FILE_DEVICE_USB_FILE_SYSTEM=0x22, Function, METHOD_BUFFERED, FILE_ANY_ACCESS)
    static uint CTL_CODE(uint f) { return (0x22u << 16) | (f << 2); }
    static uint IOCTL_USB_GET_NODE_INFORMATION = CTL_CODE(258);
    static uint IOCTL_USB_GET_NODE_CONNECTION_INFORMATION_EX = CTL_CODE(274);
    static uint IOCTL_USB_GET_DESCRIPTOR_FROM_NODE_CONNECTION = CTL_CODE(260);

    static List<string> InterfacePaths(ref Guid g)
    {
        List<string> list = new List<string>();
        IntPtr h = SetupDiGetClassDevs(ref g, IntPtr.Zero, IntPtr.Zero, 0x12);
        if (h == new IntPtr(-1)) return list;
        IFDATA dat = new IFDATA();
        dat.cbSize = Marshal.SizeOf(typeof(IFDATA));
        IntPtr buf = Marshal.AllocHGlobal(8192);
        try
        {
            for (uint i = 0; ; i++)
            {
                if (!SetupDiEnumDeviceInterfaces(h, IntPtr.Zero, ref g, i, ref dat)) break;
                for (int k = 0; k < 64; k++) Marshal.WriteByte(buf, k, 0);
                // cbSize of SP_DEVICE_INTERFACE_DETAIL_DATA fixed part as accepted on x64
                Marshal.WriteInt32(buf, 0, 8);
                int req;
                if (!SetupDiGetDeviceInterfaceDetail(h, ref dat, buf, 8192, out req, IntPtr.Zero)) continue;
                list.Add(Marshal.PtrToStringUni(new IntPtr(buf.ToInt64() + 4)));
            }
        }
        finally { Marshal.FreeHGlobal(buf); SetupDiDestroyDeviceInfoList(h); }
        return list;
    }

    static byte[] Req(SafeFileHandle hub, uint idx, byte type, byte dIdx, ushort wIndex, int len)
    {
        int total = 12 + len;
        IntPtr buf = Marshal.AllocHGlobal(total);
        try
        {
            for (int i = 0; i < total; i++) Marshal.WriteByte(buf, i, 0);
            Marshal.WriteInt32(buf, 0, (int)idx);
            Marshal.WriteByte(buf, 4, 0x80);
            Marshal.WriteByte(buf, 5, 0x06);
            Marshal.WriteInt16(buf, 6, (short)(((int)type << 8) | dIdx));
            Marshal.WriteInt16(buf, 8, (short)wIndex);
            Marshal.WriteInt16(buf, 10, (short)len);
            int ret;
            if (!DeviceIoControl(hub, IOCTL_USB_GET_DESCRIPTOR_FROM_NODE_CONNECTION, buf, total, buf, total, out ret, IntPtr.Zero))
                return null;
            int n = ret - 12; if (n < 0) n = 0; if (n > len) n = len;
            byte[] d = new byte[n];
            Marshal.Copy(new IntPtr(buf.ToInt64() + 12), d, 0, n);
            return d;
        }
        finally { Marshal.FreeHGlobal(buf); }
    }

    static string GetString(SafeFileHandle hub, uint idx, byte strIdx, ushort lang)
    {
        if (strIdx == 0) return null;
        byte[] h = Req(hub, idx, 3, strIdx, lang, 2);
        if (h == null || h.Length < 2 || h[0] < 2) return null;
        byte[] s = Req(hub, idx, 3, strIdx, lang, h[0]);
        if (s == null || s.Length < 2) return null;
        return Encoding.Unicode.GetString(s, 2, s.Length - 2);
    }

    static string Hex(byte[] d, int off, int len)
    {
        StringBuilder sb = new StringBuilder();
        for (int i = off; i < off + len && i < d.Length; i++)
        {
            if (i > off) sb.Append((i - off) % 32 == 0 ? "\n                    " : " ");
            sb.Append(d[i].ToString("x2"));
        }
        return sb.ToString();
    }

    static ushort U16(byte[] d, int o) { return (ushort)(d[o] | (d[o + 1] << 8)); }

    static string TT(ushort t)
    {
        switch (t)
        {
            case 0x0101: return "USB streaming";
            case 0x0102: return "Vendor specific";
            case 0x0201: return "Microphone";
            case 0x0202: return "Desktop microphone";
            case 0x0203: return "Personal microphone";
            case 0x0204: return "Omni-directional microphone";
            case 0x0205: return "Microphone array";
            case 0x0206: return "Processing microphone array";
            case 0x0301: return "Speaker";
            case 0x0302: return "Headphones";
            case 0x0303: return "HMD audio";
            case 0x0304: return "Desktop speaker";
            case 0x0305: return "Room speaker";
            case 0x0306: return "Communication speaker";
            case 0x0307: return "LFE speaker";
            case 0x0401: return "Handset";
            case 0x0402: return "Headset";
            case 0x0403: return "Speakerphone";
            case 0x0404: return "Speakerphone (external)";
            case 0x0405: return "Speakerphone (internal)";
            case 0x0501: return "Phone line";
            case 0x0502: return "Telephone";
            case 0x0503: return "Down line phone";
            case 0x0601: return "Analog connector";
            case 0x0602: return "Digital audio interface";
            case 0x0603: return "Line connector";
            case 0x0604: return "Legacy audio connector";
            case 0x0605: return "Multichannel audio interface";
            case 0x0606: return "Audio port";
            default: return "type 0x" + t.ToString("x4");
        }
    }

    static string CtrlMask(uint m)
    {
        if (m == 0) return "(none)";
        string[] n = { "Mute", "Volume", "Bass", "Mid", "Treble", "GraphicEQ", "AutoGain", "Delay", "BassBoost", "Loudness" };
        string s = "";
        for (int b = 0; b < 32; b++) if ((m & (1u << b)) != 0) s += (s == "" ? "" : ", ") + (b < n.Length ? n[b] : "bit" + b);
        return s;
    }

    static string ClassName(byte cls)
    {
        if (cls == 0x01) return " (Audio)";
        if (cls == 0x03) return " (HID)";
        if (cls == 0x0E) return " (Video)";
        if (cls == 0xFF) return " (Vendor-specific)";
        return "";
    }

    static List<byte> ParseConfig(byte[] d)
    {
        List<byte> hidIfaces = new List<byte>();
        int total = d[2] | (d[3] << 8);
        int bm = d[7];
        Console.WriteLine("  bNumInterfaces={0} bConfigurationValue={1} bmAttributes=0x{2:x2} ({3}{4}) bMaxPower={5} mA",
            d[4], d[5], bm, (bm & 0x40) != 0 ? "self-powered " : "bus-powered ", (bm & 0x20) != 0 ? "remote-wakeup" : "", d[8] * 2);
        int p = 9; byte cls = 0, sub = 0; ushort bcdADC = 0x100; byte ifNum = 0, ifAlt = 0;
        while (p + 2 <= Math.Min(total, d.Length))
        {
            int len = d[p]; byte type = d[p + 1];
            if (len < 2) { Console.WriteLine("  bad descriptor length at " + p); break; }
            bool ifaceDesc = type == 0x04;
            string ind = ifaceDesc ? "  " : "        ";
            string txt = "";
            int end = p + len;
            try
            {
                if (type == 0x04 && len >= 9)
                {
                    ifNum = d[p + 2]; ifAlt = d[p + 3]; cls = d[p + 5]; sub = d[p + 6];
                    if (cls == 0x03 && !hidIfaces.Contains(ifNum)) hidIfaces.Add(ifNum);
                    txt = "INTERFACE " + ifNum + " alt " + ifAlt + ": endpoints=" + d[p + 4] + " class=0x" + cls.ToString("x2")
                        + " subclass=0x" + sub.ToString("x2") + " protocol=0x" + d[p + 7].ToString("x2") + " iInterface=" + d[p + 8] + ClassName(cls);
                }
                else if (type == 0x05 && len >= 7)
                {
                    byte a = d[p + 2], at = d[p + 3];
                    ushort mps = (ushort)(d[p + 4] | (d[p + 5] << 8));
                    if (mps != 0) { int sz = mps & 0x7FF; int extra = (mps >> 11) & 3; mps = (ushort)(sz * (extra + 1)); }
                    txt = "ENDPOINT 0x" + a.ToString("x2") + " (" + ((a & 0x80) != 0 ? "IN, device->host" : "OUT, host->device") + ") type="
                        + new string[] { "control", "isochronous", "bulk", "interrupt" }[at & 3]
                        + " synch=" + new string[] { "none", "asynchronous", "adaptive", "synchronous" }[(at >> 2) & 3]
                        + " usage=" + new string[] { "data", "feedback", "implicit-feedback", "?" }[(at >> 4) & 3]
                        + " maxPacket=" + mps + " interval=" + d[p + 6];
                }
                else if (type == 0x25 && len >= 7)
                {
                    txt = "CS_ENDPOINT " + (d[p + 2] == 1 ? "EP_GENERAL" : "subtype " + d[p + 2]) + ": bmAttributes=0x" + d[p + 3].ToString("x2")
                        + ((d[p + 3] & 1) != 0 ? " [sampling-frequency control]" : "") + ((d[p + 3] & 2) != 0 ? " [pitch control]" : "")
                        + " lockDelayUnits=" + d[p + 4] + " wLockDelay=" + U16(d, p + 5);
                }
                else if (type == 0x21 && len >= 9)
                {
                    string s = "HID: bcdHID=" + d[p + 2].ToString("x2") + "." + d[p + 3].ToString("x2") + " country=" + d[p + 4] + " descriptors=" + d[p + 5];
                    for (int q = p + 6; q + 2 < end; q += 2) s += " [type=0x" + d[q].ToString("x2") + " len=" + U16(d, q + 1) + "]";
                    txt = s;
                }
                else if (type == 0x24)
                {
                    byte st = d[p + 2];
                    if (sub == 1 && st == 0x01)
                    {
                        bcdADC = U16(d, p + 3);
                        if (bcdADC >= 0x200) txt = "AC HEADER: bcdADC=" + bcdADC.ToString("x2") + " category=" + d[p + 5] + " wTotalLength=" + U16(d, p + 6) + " bmControls=0x" + U16(d, p + 8).ToString("x4");
                        else
                        {
                            txt = "AC HEADER: bcdADC=" + bcdADC.ToString("x2") + " wTotalLength=" + U16(d, p + 5) + " streaming interfaces=" + d[p + 7] + " [";
                            for (int q = 8; q < len; q++) txt += (q > 8 ? "," : "") + d[p + q];
                            txt += "]";
                        }
                    }
                    else if (sub == 2 && st == 0x01)
                    {
                        if (bcdADC >= 0x200)
                        {
                            ulong f = 0; for (int q = 13; q >= 6; q--) f = (f << 8) | d[p + q];
                            txt = "AS_GENERAL: terminal=" + d[p + 3] + " bmControls=0x" + d[p + 4].ToString("x2") + " formatType=" + d[p + 5] + " bmFormats=0x" + f.ToString("x16")
                                + " channels=" + d[p + 14] + " iChannelNames=" + d[p + 19];
                        }
                        else
                        {
                            ushort tag = U16(d, p + 5);
                            txt = "AS_GENERAL: terminal=" + d[p + 3] + " delay=" + d[p + 4] + " wFormatTag=0x" + tag.ToString("x4") + (tag == 1 ? " (PCM)" : tag >= 0x1000 ? " (type III)" : "");
                        }
                    }
                    else if (sub == 2 && st == 0x02)
                    {
                        if (bcdADC >= 0x200) txt = "FORMAT_TYPE: type=" + d[p + 3] + " subslotSize=" + d[p + 4] + " bitResolution=" + d[p + 5];
                        else
                        {
                            txt = "FORMAT_TYPE: type=" + d[p + 3] + " channels=" + d[p + 4] + " subframeSize=" + d[p + 5] + " bitResolution=" + d[p + 6] + " samFreqType=" + d[p + 7] + " freqs=[";
                            int q = p + 8;
                            while (q + 2 < end) { txt += (q > p + 8 ? "," : "") + (d[q] | (d[q + 1] << 8) | (d[q + 2] << 16)); q += 3; }
                            txt += "]" + (d[p + 7] == 0 ? " (lower..upper bounds, continuous range)" : "");
                        }
                    }
                    else if (sub == 1)
                    {
                        if (bcdADC >= 0x200)
                        {
                            if (st == 0x20)
                            {
                                ushort it = U16(d, p + 4);
                                txt = "INPUT_TERMINAL id=" + d[p + 3] + ": " + TT(it) + " assoc=" + d[p + 6] + " clockSource=" + d[p + 7] + " channels=" + d[p + 8]
                                    + " bmControls=0x" + U16(d, p + 14).ToString("x4") + " iTerminal=" + d[p + 16];
                            }
                            else if (st == 0x21)
                            {
                                ushort it = U16(d, p + 4);
                                txt = "OUTPUT_TERMINAL id=" + d[p + 3] + ": " + TT(it) + " assoc=" + d[p + 6] + " source=" + d[p + 7] + " clockSource=" + d[p + 8] + " iTerminal=" + d[p + 11];
                            }
                            else if (st == 0x40)
                            {
                                bool hasI = (len - 5) % 4 == 1;
                                txt = "FEATURE_UNIT id=" + d[p + 3] + " source=" + d[p + 4] + (hasI ? " iFeature=" + d[end - 1] : "");
                                for (int q = p + 5; q + 4 <= end - (hasI ? 1 : 0) && q + 4 <= d.Length; q += 4)
                                {
                                    uint m = (uint)(d[q] | (d[q + 1] << 8) | (d[q + 2] << 16) | (d[q + 3] << 24));
                                    txt += "\n                      controls[" + (q - p - 5) / 4 + "]: 0x" + m.ToString("x8") + " = " + CtrlMask(m);
                                }
                            }
                            else txt = "AC entity subtype=0x" + st.ToString("x2");
                        }
                        else
                        {
                            if (st == 0x02)
                            {
                                ushort it = U16(d, p + 4);
                                txt = "INPUT_TERMINAL id=" + d[p + 3] + ": " + TT(it) + " assoc=" + d[p + 6] + " channels=" + d[p + 7] + " channelConfig=0x" + U16(d, p + 8).ToString("x4")
                                    + " iChannelNames=" + d[p + 10] + " iTerminal=" + d[p + 11];
                            }
                            else if (st == 0x03)
                            {
                                ushort it = U16(d, p + 4);
                                txt = "OUTPUT_TERMINAL id=" + d[p + 3] + ": " + TT(it) + " assoc=" + d[p + 6] + " source=" + d[p + 7] + " iTerminal=" + d[p + 8];
                            }
                            else if (st == 0x06)
                            {
                                int cs = d[p + 5];
                                txt = "";
                                if (cs < 1 || cs > 4) { txt = "(bad bControlSize=" + cs + ") "; cs = 1; }
                                bool hasI = (len - 6) % cs == 1;
                                txt += "FEATURE_UNIT id=" + d[p + 3] + " source=" + d[p + 4] + " controlSize=" + cs + (hasI ? " iFeature=" + d[end - 1] : "");
                                for (int q = p + 6; q + cs <= end - (hasI ? 1 : 0) && q + cs <= d.Length; q += cs)
                                {
                                    uint m = 0; for (int b = 0; b < cs; b++) m |= (uint)d[q + b] << (8 * b);
                                    txt += "\n                      controls[" + (q - p - 6) / cs + "]: 0x" + m.ToString("x" + (cs * 2)) + " = " + CtrlMask(m);
                                }
                            }
                            else if (st == 0x07 || st == 0x08)
                            {
                                int np = d[p + 6]; string src = "";
                                for (int q = 0; q < np; q++) src += (q > 0 ? "," : "") + d[p + 7 + q];
                                int o = 7 + np; int cs = d[p + o + 4];
                                if (cs < 1 || cs > 4) cs = 1;
                                bool hasI = (end - (p + o + 5)) % cs == 1;
                                txt = (st == 0x07 ? "PROCESSING_UNIT" : "EXTENSION_UNIT") + " id=" + d[p + 3] + " type=0x" + U16(d, p + 4).ToString("x4") + " sources=[" + src + "] channels=" + d[p + o]
                                    + " channelConfig=0x" + U16(d, p + o + 1).ToString("x4") + " controlSize=" + cs + (hasI ? " iUnit=" + d[end - 1] : "");
                                for (int q = p + o + 5; q + cs <= end - (hasI ? 1 : 0) && q + cs <= d.Length; q += cs)
                                {
                                    uint m = 0; for (int b = 0; b < cs; b++) m |= (uint)d[q + b] << (8 * b);
                                    txt += "\n                      controls[" + (q - p - o - 5) / cs + "]: 0x" + m.ToString("x" + (cs * 2)) + " = " + CtrlMask(m);
                                }
                            }
                            else txt = "AC entity subtype=0x" + st.ToString("x2");
                        }
                    }
                    else txt = "CS_INTERFACE subclass=" + sub + " subtype=0x" + st.ToString("x2");
                }
            }
            catch (Exception e) { txt = "(parse error: " + e.Message + ")"; }
            Console.WriteLine(ind + "@" + p.ToString("000") + " len=" + len.ToString("000") + " type=0x" + type.ToString("x2") + " : " + Hex(d, p, len));
            if (txt != "") Console.WriteLine(ind + "   -> " + txt);
            p += len;
        }
        return hidIfaces;
    }

    static void Dump(SafeFileHandle hub, uint idx, CONNINFO c)
    {
        string[] speeds = { "Low (1.5 Mbps)", "Full (12 Mbps)", "High (480 Mbps)", "Super (5 Gbps)" };
        DEVDESC d = c.dev;
        Console.WriteLine("=== Device on port " + idx + " ===");
        Console.WriteLine("VID_" + d.idVendor.ToString("X4") + " PID_" + d.idProduct.ToString("X4") + "  bcdDevice=" + d.bcdDevice.ToString("x4") + "  bcdUSB=" + d.bcdUSB.ToString("x4")
            + "  speed=" + (c.Speed < 4 ? speeds[c.Speed] : c.Speed.ToString()) + "  bMaxPacketSize0=" + d.bMaxPacketSize0
            + "  bDeviceClass=0x" + d.bDeviceClass.ToString("x2") + "  bNumConfigurations=" + d.bNumConfigurations + "  address=" + c.DeviceAddress);
        Console.WriteLine("current configuration=" + c.CurrentConfigurationValue + "  pipes opened by driver=" + c.NumberOfOpenPipes
            + "  connection status=" + c.ConnectionStatus + (c.ConnectionStatus == 1 ? " (DeviceConnected)" : ""));

        byte[] cfg = Req(hub, idx, 2, 0, 0, 9);
        if (cfg == null || cfg.Length < 9) { Console.WriteLine("failed to read configuration descriptor, err=" + Marshal.GetLastWin32Error()); return; }
        int total = cfg[2] | (cfg[3] << 8);
        cfg = Req(hub, idx, 2, 0, 0, total);
        if (cfg == null || cfg.Length < total) { Console.WriteLine("failed to read full configuration descriptor, err=" + Marshal.GetLastWin32Error()); return; }

        List<byte> hidIfaces = ParseConfig(cfg);

        ushort lang = 0x0409;
        byte[] langs = Req(hub, idx, 3, 0, 0, 255);
        if (langs != null && langs.Length >= 4) lang = (ushort)(langs[2] | (langs[3] << 8));
        Console.WriteLine("  languageId=0x" + lang.ToString("x4"));

        List<byte> strs = new List<byte>();
        if (d.iManufacturer != 0) strs.Add(d.iManufacturer);
        if (d.iProduct != 0) strs.Add(d.iProduct);
        if (d.iSerialNumber != 0) strs.Add(d.iSerialNumber);
        if (cfg[6] != 0) strs.Add(cfg[6]);
        int p = 9;
        while (p + 2 <= total)
        {
            int len = cfg[p]; if (len < 2) break;
            if (cfg[p + 1] == 0x04 && len >= 9 && cfg[p + 8] != 0) strs.Add(cfg[p + 8]);
            p += len;
        }
        foreach (byte s in strs)
        {
            string v = GetString(hub, idx, s, lang);
            Console.WriteLine("  string 0x" + s.ToString("x2") + " = " + (v == null ? "(not available)" : "\"" + v + "\""));
        }

        foreach (byte iface in hidIfaces)
        {
            byte[] rd = Req(hub, idx, 0x22, 0, iface, 4096);
            Console.WriteLine("  --- HID report descriptor of interface " + iface + " (" + (rd == null ? 0 : rd.Length) + " bytes) ---");
            if (rd != null) Console.WriteLine("    " + Hex(rd, 0, rd.Length));
        }
    }

    public static void Run(ushort vid, ushort pid)
    {
        Guid hubGuid = new Guid("f18a0e88-c30c-11d0-8815-00a0c906bed8");
        int found = 0;
        foreach (string hubPath in InterfacePaths(ref hubGuid))
        {
            using (SafeFileHandle hub = CreateFile(hubPath, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero))
            {
                if (hub.IsInvalid) { Console.WriteLine("cannot open hub " + hubPath + " err=" + Marshal.GetLastWin32Error()); continue; }
                IntPtr buf = Marshal.AllocHGlobal(128);
                int nPorts = 0; int ret;
                try
                {
                    Marshal.WriteInt32(buf, 0, 0);
                    if (DeviceIoControl(hub, IOCTL_USB_GET_NODE_INFORMATION, buf, 128, buf, 128, out ret, IntPtr.Zero)) nPorts = Marshal.ReadByte(buf, 6);
                    else Console.WriteLine("GET_NODE_INFORMATION failed, err=" + Marshal.GetLastWin32Error());
                }
                finally { Marshal.FreeHGlobal(buf); }

                int ci = Marshal.SizeOf(typeof(CONNINFO)) + 30 * Marshal.SizeOf(typeof(PIPEINFO));
                IntPtr cb = Marshal.AllocHGlobal(ci);
                try
                {
                    for (uint i = 1; i <= nPorts; i++)
                    {
                        for (int k = 0; k < ci; k++) Marshal.WriteByte(cb, k, 0);
                        Marshal.WriteInt32(cb, 0, (int)i);
                        if (!DeviceIoControl(hub, IOCTL_USB_GET_NODE_CONNECTION_INFORMATION_EX, cb, ci, cb, ci, out ret, IntPtr.Zero)) continue;
                        CONNINFO c = (CONNINFO)Marshal.PtrToStructure(cb, typeof(CONNINFO));
                        if (c.dev.idVendor != vid || c.dev.idProduct != pid) continue;
                        found++;
                        Dump(hub, i, c);
                        int connSize = Marshal.SizeOf(typeof(CONNINFO));
                        for (uint q = 0; q < c.NumberOfOpenPipes && q < 30; q++)
                        {
                            PIPEINFO pi = (PIPEINFO)Marshal.PtrToStructure(new IntPtr(cb.ToInt64() + connSize + q * Marshal.SizeOf(typeof(PIPEINFO))), typeof(PIPEINFO));
                            Console.WriteLine("  open pipe: endpoint=0x" + pi.bEndpointAddress.ToString("x2") + " attributes=0x" + pi.bmAttributes.ToString("x2") + " maxPacket=" + pi.wMaxPacketSize + " interval=" + pi.bInterval);
                        }
                    }
                }
                finally { Marshal.FreeHGlobal(cb); }
            }
        }
        Console.WriteLine("devices matched: " + found);

        Guid hidGuid = new Guid("4d1e55b2-f16f-11cf-88cb-001111000030");
        foreach (string path in InterfacePaths(ref hidGuid))
        {
            if (path.IndexOf("vid_" + vid.ToString("x4") + "&pid_" + pid.ToString("x4"), StringComparison.OrdinalIgnoreCase) < 0) continue;
            Console.WriteLine("HID collection: " + path);
            using (SafeFileHandle h = CreateFile(path, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero))
            {
                if (h.IsInvalid) { Console.WriteLine("  cannot open, err=" + Marshal.GetLastWin32Error()); continue; }
                IntPtr pp;
                if (!HidD_GetPreparsedData(h, out pp)) { Console.WriteLine("  HidD_GetPreparsedData failed, err=" + Marshal.GetLastWin32Error()); continue; }
                HDCAPS caps;
                int hr = HidP_GetCaps(pp, out caps);
                HidD_FreePreparsedData(pp);
                Console.WriteLine("  usagePage=0x" + caps.UsagePage.ToString("x4") + " usage=0x" + caps.Usage.ToString("x4")
                    + " inputReportBytes=" + caps.InputReportByteLength + " outputReportBytes=" + caps.OutputReportByteLength + " featureReportBytes=" + caps.FeatureReportByteLength
                    + " inputButtonCaps=" + caps.NumberInputButtonCaps + " inputValueCaps=" + caps.NumberInputValueCaps);
            }
        }
    }

    static string HexDump(IntPtr p, int n)
    {
        StringBuilder sb = new StringBuilder();
        byte[] b = new byte[n]; Marshal.Copy(p, b, 0, n);
        for (int i = 0; i < n; i++)
        {
            if (i % 16 == 0) sb.Append("\n    ").Append(i.ToString("000")).Append(": ");
            sb.Append(b[i].ToString("x2")).Append(' ');
        }
        return sb.ToString();
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp
[UsbDump]::Run(0x8087, 0x1024)
