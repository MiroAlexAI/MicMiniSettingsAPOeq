# Read-only: list active capture endpoints (what the app's device picker will show)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$src = @'
using System;
using System.Runtime.InteropServices;

public static class CapList
{
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    public class MMDeviceEnumeratorCom { }

    [StructLayout(LayoutKind.Sequential)]
    public struct PropertyKey { public Guid fmtid; public uint pid; }

    [StructLayout(LayoutKind.Explicit)]
    public struct PropVariant { [FieldOffset(0)] public short vt; [FieldOffset(8)] public IntPtr pointer; }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDeviceEnumerator
    {
        [PreserveSig] int EnumAudioEndpoints(int flow, uint mask, out IntPtr devices);
        [PreserveSig] int GetDefaultAudioEndpoint(int flow, int role, out IntPtr endpoint);
        [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IntPtr device);
        [PreserveSig] int RegisterEndpointNotificationCallback(IntPtr c);
        [PreserveSig] int UnregisterEndpointNotificationCallback(IntPtr c);
    }
    [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDeviceCollection
    {
        [PreserveSig] int GetCount(out uint count);
        [PreserveSig] int Item(uint index, out IntPtr device);
    }
    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMMDevice
    {
        [PreserveSig] int Activate(ref Guid iid, uint clsCtx, IntPtr param, [MarshalAs(UnmanagedType.IUnknown)] out object iface);
        [PreserveSig] int OpenPropertyStore(uint access, out IntPtr store);
        [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
        [PreserveSig] int GetState(out uint state);
    }
    [ComImport, Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IPropertyStore
    {
        [PreserveSig] int GetCount(out uint c);
        [PreserveSig] int GetAt(uint i, out PropertyKey k);
        [PreserveSig] int GetValue(ref PropertyKey k, out PropVariant v);
        [PreserveSig] int SetValue(ref PropertyKey k, ref PropVariant v);
        [PreserveSig] int Commit();
    }

    public static void Run()
    {
        IMMDeviceEnumerator en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
        IntPtr collPtr;
        int hr = en.EnumAudioEndpoints(1, 1, out collPtr);
        if (hr != 0) { Console.WriteLine("enum failed 0x" + hr.ToString("x8")); return; }
        IMMDeviceCollection coll = (IMMDeviceCollection)Marshal.GetObjectForIUnknown(collPtr);
        uint n; coll.GetCount(out n);
        PropertyKey nameKey; nameKey.fmtid = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"); nameKey.pid = 14;
        for (uint i = 0; i < n; i++)
        {
            IntPtr devPtr; coll.Item(i, out devPtr);
            IMMDevice dev = (IMMDevice)Marshal.GetObjectForIUnknown(devPtr);
            string id; dev.GetId(out id);
            string name = id;
            IntPtr st; 
            if (dev.OpenPropertyStore(0, out st) == 0)
            {
                IPropertyStore store = (IPropertyStore)Marshal.GetObjectForIUnknown(st);
                PropertyKey k = nameKey; PropVariant v;
                if (store.GetValue(ref k, out v) == 0 && v.vt == 31 && v.pointer != IntPtr.Zero) name = Marshal.PtrToStringUni(v.pointer);
            }
            Console.WriteLine(name + "  |  " + id);
        }
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp
[CapList]::Run()
