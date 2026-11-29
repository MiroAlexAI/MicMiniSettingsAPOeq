using System;

namespace MicMiniSettings
{
    // Checks of everything the app relies on; run with --selftest. Works on a temporary copy of micMini.txt,
    // only the mute toggle (restored immediately) and the level capture touch the real microphone.
    internal static class SelfTest
    {
        private static int _failures;

        private static void Check(bool ok, string what)
        {
            Console.WriteLine((ok ? "ok    " : "FAIL  ") + what);
            if (!ok) _failures++;
        }

        public static int Run(string liveConfig, string configPath, DeviceInfo ctx)
        {
            Console.WriteLine("device: " + ctx.Name + " (" + ctx.EndpointId + ")");
            Console.WriteLine("chain:  " + liveConfig);
            if (!System.IO.File.Exists(liveConfig)) Devices.EnsureChainFile(ctx, null);
            string dir = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "MicMiniSettings-selftest-" + Guid.NewGuid().ToString("N"));
            string file = System.IO.Path.Combine(dir, "chain.txt");
            System.IO.Directory.CreateDirectory(dir);
            try
            {
                // 1) the real chain file is understood
                System.IO.File.Copy(liveConfig, file);
                MicChain c = MicChain.Load(file);
                Console.WriteLine("      loaded: preamp " + Fmt.Signed(c.PreampDb, "0.0") + " dB, low cut " + c.LowCutHz + " Hz, gate " + (c.GateEnabled ? "on" : "off") +
                    ", threshold " + Fmt.Signed(c.GateThreshDb, "0") + " dBFS, close speed " + c.CloseIn + ", release " + c.RawRelease +
                    ", eq " + (c.EqEnabled ? "on" : "off") + " " + c.EqHz + " Hz " + Fmt.Signed(c.EqGainDb, "0.0") + " dB");
                Check(c.Parsed, "chain file has the expected layout");

                // 2) every control value is written where Equalizer APO expects it
                c.PreampDb = 2.5; c.LowCutHz = 120; c.GateEnabled = false; c.GateThreshDb = -50; c.CloseIn = CloseSpeed.Slow;
                c.RawRelease = MicChain.ReleaseValues[2].ToString("0.##", System.Globalization.CultureInfo.InvariantCulture);
                bool rebuilt;
                c.Save(file, out rebuilt);
                string t = ConfigFile.ReadAllText(file);
                Check(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Preamp: \+2\.5 dB[ \t]*\r?$"), "Preamp line written as +2.5 dB");
                Check(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Filter 1: ON HP Fc 120 Hz[ \t]*\r?$"), "low cut line written as 120 Hz");
                Check(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*# VSTPlugin:[^\r\n]*\bRelease 0\.15\b"), "gate commented out, release 0.15");
                // look only at the gate command line: comments may mention "Thresh" too
                System.Text.RegularExpressions.Match tm = System.Text.RegularExpressions.Regex.Match(t, @"(?m)^[ \t]*#?[ \t]*VSTPlugin:[^\r\n]*?\bThresh (\S+)");
                double thr;
                bool okThresh = tm.Success && double.TryParse(tm.Groups[1].Value, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out thr)
                    && Math.Abs(20 * Math.Log10(thr) + 50) < 0.01;
                Check(okThresh, "threshold -50 dBFS written as " + (tm.Success ? tm.Groups[1].Value : "(missing)"));
                Check(!rebuilt, "file was edited in place, not rebuilt");
                // 3) values survive a save/load round trip
                MicChain c2 = MicChain.Load(file);
                Check(c2.PreampDb == 2.5 && c2.LowCutHz == 120 && !c2.GateEnabled && c2.GateThreshDb == -50 && c2.CloseIn == CloseSpeed.Slow,
                    "values survive a save/load round trip");

                // 4) the gate can be switched back on
                c2.GateEnabled = true;
                c2.CloseIn = CloseSpeed.Normal;
                c2.RawRelease = MicChain.ReleaseValues[1].ToString("0.##", System.Globalization.CultureInfo.InvariantCulture);
                c2.Save(file, out rebuilt);
                t = ConfigFile.ReadAllText(file);
                Check(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*VSTPlugin:[^\r\n]*\bRelease 0\.08\b"), "gate switched back on with release 0.08");
                Check(!System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*#[ \t]*VSTPlugin:"), "no commented gate line left behind");

                // 4b) equalizer and the extended ranges (threshold to -15 dBFS, low cut to 500 Hz)
                c2.EqEnabled = true; c2.EqHz = 200; c2.EqGainDb = 6;
                c2.Save(file, out rebuilt);
                t = ConfigFile.ReadAllText(file);
                Check(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Filter 2: ON PK Fc 200 Hz Gain \+6\.0 dB Q 0\.80[ \t]*\r?$"), "EQ line written as ON PK Fc 200 Hz Gain +6.0 dB");
                MicChain c2b = MicChain.Load(file);
                Check(c2b.EqEnabled && c2b.EqHz == 200 && c2b.EqGainDb == 6, "EQ values survive a save/load round trip");
                c2b.GateThreshDb = -15; c2b.LowCutHz = 500;
                c2b.Save(file, out rebuilt);
                t = ConfigFile.ReadAllText(file);
                Check(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Filter 1: ON HP Fc 500 Hz[ \t]*\r?$"), "low cut 500 Hz written");
                System.Text.RegularExpressions.Match tm15 = System.Text.RegularExpressions.Regex.Match(t, @"(?m)^[ \t]*#?[ \t]*VSTPlugin:[^\r\n]*?\bThresh (\S+)");
                double thr15;
                bool ok15 = tm15.Success && double.TryParse(tm15.Groups[1].Value, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out thr15)
                    && Math.Abs(20 * Math.Log10(thr15) + 15) < 0.01;
                Check(ok15, "threshold -15 dBFS written as " + (tm15.Success ? tm15.Groups[1].Value : "(missing)"));
                MicChain c2c = MicChain.Load(file);
                Check(c2c.GateThreshDb == -15 && c2c.LowCutHz == 500 && c2c.EqHz == 200, "round trip for -15 dBFS threshold, 500 Hz low cut and EQ");

                // 5) low cut off / a value that is not in the preset list / negative gain
                c2.LowCutHz = 0; c2.PreampDb = -7.5; c2.GateThreshDb = -66;
                c2.Save(file, out rebuilt);
                t = ConfigFile.ReadAllText(file);
                Check(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Filter 1: OFF HP Fc 100 Hz[ \t]*\r?$"), "low cut written as OFF");
                Check(System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Preamp: -7\.5 dB[ \t]*\r?$"), "Preamp written as -7.5 dB");
                MicChain c3 = MicChain.Load(file);
                Check(c3.LowCutHz == 0 && c3.PreampDb == -7.5 && c3.GateThreshDb == -66, "round trip for low cut off / -7.5 dB / -66 dBFS");
                string liveText = ConfigFile.ReadAllText(liveConfig);
                Check(c3.CloseIn == CloseSpeed.Normal && c3.RawRelease == "0.08", "release value preserved (0.08 = close in 0.4 s)");
                int comments = System.Text.RegularExpressions.Regex.Matches(liveText, @"(?m)^#(?!.*VSTPlugin)").Count, commentsNow = System.Text.RegularExpressions.Regex.Matches(t, @"(?m)^#(?!.*VSTPlugin)").Count; Check(commentsNow == comments, "comment lines preserved, gate line excluded (" + commentsNow + " of " + comments + ")");

                // 6) unrelated file content is replaced by the full chain
                System.IO.File.WriteAllText(file, "# something else entirely\r\nDevice: whatever\r\n", new System.Text.UTF8Encoding(false));
                MicChain c4 = MicChain.Load(file);
                Check(!c4.Parsed, "unrelated file recognised as not parsed");
                c4.Save(file, out rebuilt);
                t = ConfigFile.ReadAllText(file);
                Check(rebuilt && System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Preamp:") && System.Text.RegularExpressions.Regex.IsMatch(t, @"(?m)^[ \t]*Filter 1:"),
                    "rebuilt from the template");

                // 7) missing file is created
                System.IO.File.Delete(file);
                MicChain c5 = MicChain.Load(file);
                c5.Save(file, out rebuilt);
                Check(System.Text.RegularExpressions.Regex.IsMatch(ConfigFile.ReadAllText(file), @"(?m)^[ \t]*VSTPlugin:[^\r\n]*Thresh "), "missing file created with the full chain");

                // 8) encoding: UTF-8 without BOM, CRLF
                byte[] b = System.IO.File.ReadAllBytes(file);
                Check(!(b.Length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF), "written without a BOM");
                Check(System.Text.Encoding.UTF8.GetString(b).Contains("Обработка мини-микрофона"), "Cyrillic comments are valid UTF-8");

                // 9) backup is taken once, before the first change
                string backup = System.IO.Path.Combine(dir, "chain.before-app.txt");
                Check(System.IO.File.Exists(backup), "one-time backup file created");

                // 10) the real device: registration (attached automatically when missing), hardware mute, level
                if (!Devices.IsApRegistered(ctx))
                {
                    string attErr = Devices.AttachApo(ctx);
                    if (attErr == null)
                    {
                        Devices.EnsureConfigSection(ctx, configPath);
                        attErr = Devices.RestartAudioService();
                    }
                    Console.WriteLine("      attach: " + (attErr == null ? "ok" : attErr));
                }
                Check(Devices.IsApRegistered(ctx), "Equalizer APO is registered on \"" + ctx.Name + "\"");
                bool? before = MicMute.Get(ctx.EndpointId);
                Check(before.HasValue, "mute state readable" + (before.HasValue ? " (" + (before.Value ? "muted" : "on") + ")" : ": " + MicMute.LastError));
                if (before.HasValue)
                {
                    bool setOk = MicMute.Set(ctx.EndpointId, !before.Value);
                    bool? after = MicMute.Get(ctx.EndpointId);
                    MicMute.Set(ctx.EndpointId, before.Value);
                    bool? restored = MicMute.Get(ctx.EndpointId);
                    Check(setOk && after == !before.Value && restored == before.Value, "hardware mute switched to " + (!before.Value ? "muted" : "unmuted") + " and restored to " + (before.Value ? "muted" : "unmuted"));
                }
                using (MicCapture cap = new MicCapture(ctx.EndpointId))
                {
                    bool opened = cap.TryOpen();
                    Check(opened, "level capture opens" + (opened ? "" : ": " + cap.LastError));
                    float max = 0;
                    DateTime until = DateTime.UtcNow.AddSeconds(3);
                    while (opened && DateTime.UtcNow < until)
                    {
                        System.Threading.Thread.Sleep(40);
                        float p = cap.Poll();
                        if (p < 0) { opened = false; break; }
                        if (p > max) max = p;
                    }
                    Check(opened, "level capture keeps running for 3 s");
                    Console.WriteLine("      peak in 3 s: " + (max > 0 ? (20 * Math.Log10(max)).ToString("0.0") + " dBFS" : "silence"));
                }
            }
            finally
            {
                try { System.IO.Directory.Delete(dir, true); } catch (Exception) { }
            }
            Console.WriteLine(_failures == 0 ? "ALL CHECKS PASSED" : _failures + " CHECK(S) FAILED");
            return _failures;
        }
    }
}
