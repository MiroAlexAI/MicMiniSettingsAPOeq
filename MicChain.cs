using System;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;

namespace MicMiniSettings
{
    internal enum CloseSpeed { Fast, Normal, Slow }

    // The mic's processing chain as stored in micMini.txt (processed by Equalizer APO, hot-reloaded on save).
    // The file is edited in place: only the four lines this app owns are touched, comments stay.
    internal sealed class MicChain
    {
        public const double PreampMin = -24, PreampMax = 24;
        public const double ThreshMin = -80, ThreshMax = -15;
        public const double EqGainMax = 12;

        public double PreampDb;
        public int LowCutHz;                    // 0 = off
        public bool GateEnabled = true;
        public double GateThreshDb = -66;
        public CloseSpeed CloseIn = CloseSpeed.Normal;
        public string RawRelease = "0.08";     // kept as found unless the user picks another close speed
        public bool EqEnabled;                  // "Filter 2: PK ..." - low voice boost
        public int EqHz = 150;
        public double EqGainDb;
        public bool Parsed;                    // false: file missing or not in the expected layout

        public static readonly int[] LowCutChoices = { 0, 60, 80, 100, 120, 150, 200, 250, 300, 400, 500 };
        public static readonly int[] EqChoices = { 100, 125, 150, 200, 250, 300 };
        public static readonly double[] ReleaseValues = { 0.02, 0.08, 0.15 };   // closes about 0.2 / 0.4 / 0.7 s after the sound

        private static readonly Regex PreampRx = new Regex(@"(?m)^[ \t]*Preamp:[ \t]*[-+]?\d+(?:[.,]\d+)?[ \t]*dB[ \t]*\r?$", RegexOptions.Compiled);
        private static readonly Regex LowCutRx = new Regex(@"(?m)^[ \t]*Filter[ \t]*1:[ \t]*(ON|OFF)[ \t]+HP[ \t]+Fc[ \t]*(\d+)[ \t]*Hz[ \t]*\r?$", RegexOptions.Compiled);
        private static readonly Regex EqRx = new Regex(@"(?m)^[ \t]*Filter[ \t]*2:[ \t]*(ON|OFF)[ \t]+PK[ \t]+Fc[ \t]*(\d+)[ \t]*Hz[ \t]+Gain[ \t]*([-+]?\d+(?:[.,]\d+)?)[ \t]*dB[ \t]+Q[ \t]+[\d.,]+[ \t]*\r?$", RegexOptions.Compiled);
        private static readonly Regex GateRx = new Regex(@"(?m)^[ \t]*#?[ \t]*VSTPlugin:[^\r\n]*", RegexOptions.Compiled);
        private static readonly Regex ThreshRx = new Regex(@"\bThresh[ \t]+\S+", RegexOptions.Compiled);
        private static readonly Regex ReleaseRx = new Regex(@"\bRelease[ \t]+\S+", RegexOptions.Compiled);
        private static readonly Regex NumberRx = new Regex(@"[-+]?\d+(?:[.,]\d+)?", RegexOptions.Compiled);

        private const string GateLibrary = @"C:\Program Files\VSTPlugins\ReaPlugs\reagate-standalone.dll";
        private const string GateTail = "Hipass 0 Pre-open 0.011227 Attack 0.0127353 Lowpass 1 AudIn 0 Dry 3.16228e-8 Wet 1 Noise 3.16228e-8 Hystrsis 1 PreviewF 0 \"RMS size\" 0 Usemidi 0 MidiNote 0.543307 MidiChan 0 InvrtWet 0";

        public static MicChain Load(string path)
        {
            MicChain c = new MicChain();
            if (File.Exists(path)) c.Read(ConfigFile.ReadAllText(path));
            return c;
        }

        public void Read(string text)
        {
            Match m = PreampRx.Match(text);
            Parsed = m.Success;
            double d;
            if (m.Success)
            {
                Match n = NumberRx.Match(m.Value);
                if (n.Success && TryNum(n.Value, out d)) PreampDb = Clamp(d, PreampMin, PreampMax);
            }
            m = LowCutRx.Match(text);
            if (m.Success)
            {
                int hz;
                if (int.TryParse(m.Groups[2].Value, out hz)) LowCutHz = m.Groups[1].Value == "ON" ? hz : 0;
            }
            m = EqRx.Match(text);
            if (m.Success)
            {
                int hz; double gain;
                if (int.TryParse(m.Groups[2].Value, out hz)) EqHz = hz;
                if (TryNum(m.Groups[3].Value, out gain)) EqGainDb = Clamp(gain, 0, EqGainMax);
                EqEnabled = m.Groups[1].Value == "ON" && EqGainDb > 0;
            }
            m = GateRx.Match(text);
            if (m.Success)
            {
                GateEnabled = !m.Value.TrimStart().StartsWith("#");
                Match t = Regex.Match(m.Value, @"\bThresh[ \t]+(\S+)");
                if (t.Success && TryNum(t.Groups[1].Value, out d) && d > 0) GateThreshDb = Math.Round(Clamp(20 * Math.Log10(d), ThreshMin, ThreshMax));
                Match r = Regex.Match(m.Value, @"\bRelease[ \t]+(\S+)");
                if (r.Success && TryNum(r.Groups[1].Value, out d) && d > 0)
                {
                    RawRelease = r.Groups[1].Value;
                    CloseIn = NearestRelease(d);
                }
            }
        }

        public string Apply(string text)
        {
            string nl = text.Contains("\r\n") ? "\r\n" : "\n";
            if (!PreampRx.IsMatch(text)) text = BuildTemplate();     // layout not recognised: start from the known chain

            text = PreampRx.Replace(text, "Preamp: " + FormatPreamp(PreampDb) + " dB");

            string lowLine = "Filter 1: " + (LowCutHz > 0 ? "ON" : "OFF") + " HP Fc " + (LowCutHz > 0 ? LowCutHz : 100) + " Hz";
            if (LowCutRx.IsMatch(text)) text = LowCutRx.Replace(text, lowLine);
            else text = InsertBeforePreamp(text, lowLine, nl);

            string eqLine = "Filter 2: " + (EqEnabled && EqGainDb > 0 ? "ON" : "OFF") + " PK Fc " + EqHz + " Hz Gain " + FormatPreamp(EqGainDb) + " dB Q 0.80";
            if (EqRx.IsMatch(text)) text = EqRx.Replace(text, eqLine);
            else text = InsertBeforePreamp(text, eqLine, nl);

            Match g = GateRx.Match(text);
            if (!g.Success)
            {
                if (GateEnabled) text = InsertBeforePreamp(text, GateLine(), nl);
            }
            else
            {
                string core = g.Value.TrimStart();
                if (core.StartsWith("#")) core = core.Substring(1).TrimStart();
                core = ThreshRx.Replace(core, "Thresh " + FormatThresh(GateThreshDb));
                core = ReleaseRx.Replace(core, "Release " + RawRelease);
                string line = GateEnabled ? core : "# " + core;
                text = text.Substring(0, g.Index) + line + text.Substring(g.Index + g.Length);
            }
            return text;
        }

        public void Save(string path, out bool rebuiltFromTemplate)
        {
            string text = File.Exists(path) ? ConfigFile.ReadAllText(path) : null;
            rebuiltFromTemplate = text == null || !PreampRx.IsMatch(text);
            if (rebuiltFromTemplate) text = BuildTemplate();
            string result = Apply(text);
            if (result == text && File.Exists(path)) return;          // nothing to write
            ConfigFile.BackupOnce(path);
            ConfigFile.WriteAllText(path, result);
        }

        private string GateLine()
        {
            return "VSTPlugin: Library \"" + GateLibrary + "\" SignIn 0 Thresh " + FormatThresh(GateThreshDb) + " Hold 0.1 " +
                "Release " + RawRelease + " " + GateTail;
        }

        // The complete chain with the current values, used when the file is missing or has an unknown layout.
        public string BuildTemplate()
        {
            StringBuilder sb = new StringBuilder();
            sb.AppendLine("# Обработка мини-микрофона «МикрофонМИНИ (USB.MIC)». Подключается из config.txt.");
            sb.AppendLine("# Этот файл правит программа «Настройка микрофона»; вручную тоже можно.");
            sb.AppendLine("# Аппаратный регулятор громкости у этого микрофона не работает, поэтому уровень задаётся здесь.");
            sb.AppendLine();
            sb.AppendLine("# --- 1. Срез низких частот: убирает гул, стук по столу, ветер и шумы от рук ---");
            sb.AppendLine("Filter 1: " + (LowCutHz > 0 ? "ON" : "OFF") + " HP Fc " + (LowCutHz > 0 ? LowCutHz : 100) + " Hz");
            sb.AppendLine();
            sb.AppendLine("# --- 2. Эквалайзер: приподнять низкий голос ---");
            sb.AppendLine("Filter 2: " + (EqEnabled && EqGainDb > 0 ? "ON" : "OFF") + " PK Fc " + EqHz + " Hz Gain " + FormatPreamp(EqGainDb) + " dB Q 0.80");
            sb.AppendLine();
            sb.AppendLine("# --- 3. Шумовой гейт: в паузах между фразами сигнал полностью отключается ---");
            sb.AppendLine("# Стоит ДО усиления, поэтому порог не зависит от значения Preamp ниже.");
            sb.AppendLine("# Не меняйте \"RMS size\": при значении 5 гейт перестаёт закрываться.");
            sb.AppendLine(GateEnabled ? GateLine() : "# " + GateLine());
            sb.AppendLine();
            sb.AppendLine("# --- 4. Уровень микрофона (программная громкость) ---");
            sb.AppendLine("Preamp: " + FormatPreamp(PreampDb) + " dB");
            return sb.ToString();
        }

        private static string InsertBeforePreamp(string text, string line, string nl)
        {
            int at = PreampRx.Match(text).Index;
            return text.Substring(0, at) + line + nl + text.Substring(at);
        }

        public static string FormatPreamp(double db)
        {
            return db.ToString("+0.0;-0.0;0.0", CultureInfo.InvariantCulture);
        }

        private static string FormatThresh(double db)
        {
            return Math.Pow(10, db / 20).ToString("0.########", CultureInfo.InvariantCulture);
        }

        private static CloseSpeed NearestRelease(double value)
        {
            int best = 1;
            for (int i = 0; i < ReleaseValues.Length; i++)
                if (Math.Abs(Math.Log(ReleaseValues[i] / value)) < Math.Abs(Math.Log(ReleaseValues[best] / value))) best = i;
            return (CloseSpeed)best;
        }

        private static bool TryNum(string s, out double value)
        {
            return double.TryParse(s.Replace(',', '.'), NumberStyles.Float, CultureInfo.InvariantCulture, out value);
        }

        private static double Clamp(double v, double min, double max) { return Math.Max(min, Math.Min(max, v)); }
    }
}
