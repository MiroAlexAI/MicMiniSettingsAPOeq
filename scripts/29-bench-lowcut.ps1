# OFFLINE BENCH for the low-cut filter: play single tones of known frequency through the real configuration
# with Benchmark.exe (no sound is played) and compare the level of each tone with the ideal 2nd-order
# Butterworth high-pass at the configured frequency. Nothing is modified on the system.
param(
    [string]$Bench = 'C:\Program Files\EqualizerAPO\Benchmark.exe',
    [string]$Guid = '{b69780fa-b021-4d10-9d3b-f37421741c95}',
    [double]$HpHz = 100
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$work = Join-Path (Split-Path -Parent $PSScriptRoot) 'bench'
New-Item -ItemType Directory -Path $work -Force | Out-Null
$src = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

public static class WavTones
{
    static void WriteWav(string path, float[] samples, int rate)
    {
        BinaryWriter w = new BinaryWriter(new MemoryStream());
        int n = samples.Length;
        w.Write(Encoding.ASCII.GetBytes("RIFF")); w.Write(38 + n * 4); w.Write(Encoding.ASCII.GetBytes("WAVE"));
        w.Write(Encoding.ASCII.GetBytes("fmt ")); w.Write(18); w.Write((short)3); w.Write((short)1); w.Write(rate); w.Write(rate * 4); w.Write((short)4); w.Write((short)32); w.Write((short)0);
        w.Write(Encoding.ASCII.GetBytes("data")); w.Write(n * 4);
        foreach (float s in samples) w.Write(s);
        File.WriteAllBytes(path, ((MemoryStream)w.BaseStream).ToArray());
    }

    public static string[] Run(string benchExe, string work, string guid, double hpHz)
    {
        int rate = 48000; double seg = 1.6, gap = 0.4;
        double[] freqs = { 30, 50, 70, 85, 100, 130, 160, 200, 300, 500, 1000, 3000, 6000 };
        List<float> s = new List<float>();
        foreach (double f in freqs)
        {
            int ns = (int)(rate * seg), ng = (int)(rate * gap);
            for (int i = 0; i < ns; i++) { double t = i / (double)rate; s.Add((float)(0.05 * Math.Min(1.0, t / 0.02) * Math.Sin(2 * Math.PI * f * t))); }
            for (int i = 0; i < ng; i++) s.Add(0f);
        }
        string inp = Path.Combine(work, "hp-test.wav"), outp = Path.Combine(work, "hp-out.wav");
        WriteWav(inp, s.ToArray(), rate);

        System.Diagnostics.ProcessStartInfo psi = new System.Diagnostics.ProcessStartInfo(benchExe);
        psi.Arguments = "-i \"" + inp + "\" -o \"" + outp + "\" --devicename USB.MIC --connectionname USB.MIC --guid " + guid + " --nopause -v";
        psi.UseShellExecute = false; psi.RedirectStandardOutput = true; psi.RedirectStandardError = true; psi.CreateNoWindow = true;
        System.Diagnostics.Process p = System.Diagnostics.Process.Start(psi);
        string lout = p.StandardOutput.ReadToEnd(), lerr = p.StandardError.ReadToEnd(); p.WaitForExit();
        List<string> lines = new List<string>();
        foreach (string l in (lout + "\n" + lerr).Split('\n')) { string t = l.Trim(); if (t.Length > 0 && (t.Contains("rror") || t.Contains("arning") || t.Contains("Adding VST"))) lines.Add("   [bench] " + t); }
        if (!File.Exists(outp)) { lines.Add("   no output file produced (exit " + p.ExitCode + ")"); return lines.ToArray(); }

        byte[] b = File.ReadAllBytes(outp); int pos = 12, tag = 0, bits = 0, dataOff = -1, dataLen = 0;
        while (pos + 8 <= b.Length)
        {
            string id = Encoding.ASCII.GetString(b, pos, 4); int len = BitConverter.ToInt32(b, pos + 4);
            if (id == "fmt ") { tag = BitConverter.ToUInt16(b, pos + 8); bits = BitConverter.ToUInt16(b, pos + 22); }
            if (id == "data") { dataOff = pos + 8; dataLen = len; break; }
            pos += 8 + len + (len & 1);
        }
        int frames = dataLen / (bits / 8);
        Func<int, double> Sample = i => tag == 3 ? BitConverter.ToSingle(b, dataOff + i * 4) : BitConverter.ToInt16(b, dataOff + i * 2) / 32768.0;
        lines.Add(string.Format("   {0,8}  {1,12}  {2,12}", "Hz", "measured", "ideal HP"));
        int start = 0; int k = 0;
        foreach (double f in freqs)
        {
            int a = start + (int)(rate * 0.8), c = start + (int)(rate * (seg - 0.1)); double sum = 0; int cnt = 0;
            for (int i = a; i < c; i++) { double v = Sample(i); sum += v * v; cnt++; }
            double rms = Math.Sqrt(sum / cnt);
            double x = f / hpHz, q = 1 / Math.Sqrt(2);                           // Butterworth Q = 0.7071
            double ideal = (x * x) / Math.Sqrt((1 - x * x) * (1 - x * x) + (x / q) * (x / q));
            double idealDb = 20 * Math.Log10(ideal + 1e-20), measDb = rms > 1e-9 ? 20 * Math.Log10(rms / (0.05 / Math.Sqrt(2))) : -999;
            lines.Add(string.Format("   {0,8:0}  {1,10:0.0} dB  {2,10:0.0} dB{3}", f, measDb, idealDb, measDb < -60 ? "   (below measurement floor)" : ""));
            start += (int)(rate * (seg + gap)); k++;
        }
        return lines.ToArray();
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp
"low-cut filter measured through the live configuration (ideal = 2nd-order Butterworth high-pass at $HpHz Hz)"
[WavTones]::Run($Bench, $work, $Guid, $HpHz) | ForEach-Object { $_ }
