using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace MicMiniSettings
{
    internal static class Program
    {
        internal const string ConfigDirectory = @"C:\Program Files\EqualizerAPO\config";
        internal const string ConfigPath = ConfigDirectory + @"\config.txt";
        internal const string AppTitle = "Настройка микрофона";

        [STAThread]
        private static int Main(string[] args)
        {
            string configPath = ConfigPath, renderPath = null, deviceId = null;
            bool selfTest = false, render = false, shortcut = false, noElevate = false, uiTest = false, attach = false;
            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i].ToLowerInvariant();
                if (a == "--config" && i + 1 < args.Length) configPath = args[++i];
                else if (a == "--device" && i + 1 < args.Length) deviceId = args[++i];
                else if (a == "--selftest") selfTest = true;
                else if (a == "--uitest") uiTest = true;
                else if (a == "--attach") attach = true;
                else if (a == "--render" && i + 1 < args.Length) { render = true; renderPath = args[++i]; }
                else if (a == "--create-shortcut") shortcut = true;
                else if (a == "--no-elevate") noElevate = true;
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.ThreadException += delegate(object sender, ThreadExceptionEventArgs e)
            {
                MessageBox.Show(e.Exception.Message, AppTitle, MessageBoxButtons.OK, MessageBoxIcon.Error);
            };

            if (shortcut) { Shortcut.Create(); return 0; }

            DeviceInfo device = Devices.Resolve(deviceId);

            if (attach)
            {
                if (device == null) { Console.WriteLine("no capture device found"); return 1; }
                Console.WriteLine("attaching to: " + device.Name + " (" + device.EndpointId + ")  [store: " + Devices.LastStoreError + "]");
                Devices.EnsureChainFile(device, null);
                string err = Devices.AttachApo(device);
                if (err == null)
                {
                    Devices.EnsureConfigSection(device, configPath);
                    err = Devices.RestartAudioService();
                }
                Console.WriteLine(err == null
                    ? "attached, Equalizer APO registered: " + Devices.IsApRegistered(device)
                    : "attach failed: " + err);
                return err == null ? 0 : 1;
            }

            if (device == null)
            {
                MessageBox.Show("Не найден ни один включённый микрофон записи. Подключите микрофон и запустите снова.",
                    AppTitle, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return 1;
            }

            if (selfTest) return SelfTest.Run(device.ChainFile, configPath, device);

            if (uiTest)
            {
                // the real window, driven programmatically against a temporary copy of the chain file
                int failures = 0;
                Action<bool, string> check = delegate(bool ok, string what)
                {
                    Console.WriteLine((ok ? "ok    " : "FAIL  ") + what);
                    if (!ok) failures++;
                };
                string tmp = Path.Combine(Path.GetTempPath(), "MicMiniSettings-uitest-" + Guid.NewGuid().ToString("N") + ".txt");
                string backup = Path.Combine(Path.GetTempPath(), Path.GetFileNameWithoutExtension(tmp) + ".before-app.txt");
                if (File.Exists(device.ChainFile)) File.Copy(device.ChainFile, tmp);
                try
                {
                    // the form is opened against the temp file but with the real device for mute/meter
                    DeviceInfo testDevice = CloneWithChain(device, tmp);
                    using (MainForm f = new MainForm(configPath, false, testDevice)) failures += f.RunUiSelfTest(check);
                }
                finally
                {
                    try { File.Delete(tmp); } catch (Exception) { }
                    try { File.Delete(backup); } catch (Exception) { }
                }
                Console.WriteLine(failures == 0 ? "UI CHECKS PASSED" : failures + " UI CHECK(S) FAILED");
                return failures;
            }

            if (render)
            {
                using (MainForm f = new MainForm(configPath, true, device)) f.RenderToPng(renderPath);
                return 0;
            }

            if (!noElevate && !ConfigFile.DirectoryIsWritable(ConfigDirectory))
            {
                // saving into Program Files normally needs administrator rights: restart elevated once
                try
                {
                    ProcessStartInfo psi = new ProcessStartInfo(Application.ExecutablePath, BuildArgs(configPath, deviceId, noElevate));
                    psi.Verb = "runas";
                    psi.UseShellExecute = true;
                    Process.Start(psi);
                    return 0;
                }
                catch (Exception) { /* elevation declined: continue, the window will report read-only mode */ }
            }
            Application.Run(new MainForm(configPath, false, device));
            return 0;
        }

        private static string BuildArgs(string configPath, string deviceId, bool noElevate)
        {
            StringBuilder sb = new StringBuilder();
            if (configPath != ConfigPath) sb.Append("--config \"").Append(configPath).Append("\" ");
            if (deviceId != null) sb.Append("--device \"").Append(deviceId).Append("\" ");
            sb.Append("--no-elevate");
            return sb.ToString();
        }

        // a DeviceInfo that points at another chain file (used by --uitest to run against a temp copy)
        private static DeviceInfo CloneWithChain(DeviceInfo d, string chainFile)
        {
            DeviceInfo c = new DeviceInfo();
            c.EndpointId = d.EndpointId;
            c.Name = d.Name;
            c.Guid = d.Guid;
            c.RegistryGuid = d.RegistryGuid;
            c.ChainFile = chainFile;
            return c;
        }
    }

    internal static class ConfigFile
    {
        private static readonly UTF8Encoding Utf8 = new UTF8Encoding(false);

        public static bool DirectoryIsWritable(string directory)
        {
            string probe = Path.Combine(directory, "~micmini-write-probe.tmp");
            try
            {
                File.WriteAllBytes(probe, new byte[0]);
                File.Delete(probe);
                return true;
            }
            catch (Exception) { return false; }
        }

        public static string ReadAllText(string path)
        {
            byte[] bytes = File.ReadAllBytes(path);
            int start = bytes.Length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF ? 3 : 0;
            return Utf8.GetString(bytes, start, bytes.Length - start);
        }

        public static void WriteAllText(string path, string text)
        {
            // plain overwrite: the way every verified test wrote the file, and what Equalizer APO's watcher picks up
            File.WriteAllBytes(path, Utf8.GetBytes(text));
        }

        public static DateTime LastWriteTimeUtc(string path)
        {
            try { return File.GetLastWriteTimeUtc(path); }
            catch (Exception) { return DateTime.MinValue; }
        }

        // one-time snapshot taken right before the app changes the file for the first time
        public static void BackupOnce(string path)
        {
            string backup = Path.Combine(Path.GetDirectoryName(path), Path.GetFileNameWithoutExtension(path) + ".before-app.txt");
            if (File.Exists(path) && !File.Exists(backup)) File.Copy(path, backup);
        }
    }
}
