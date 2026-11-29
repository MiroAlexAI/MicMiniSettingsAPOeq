# OFFLINE BENCH for the mic chain: run a synthetic test signal through the real Equalizer APO configuration
# with the bundled Benchmark.exe (no sound is played). Several ReaGate parameter variants are compared by
# rewriting the VSTPlugin line of micMini.txt; the original file bytes are restored in finally{}.
param(
    [string]$MicConfig = 'C:\Program Files\EqualizerAPO\config\micMini.txt',
    [string]$Bench = 'C:\Program Files\EqualizerAPO\Benchmark.exe',
    [string]$Guid = '{b69780fa-b021-4d10-9d3b-f37421741c95}',
    [string]$Vst = 'C:\Program Files\VSTPlugins\ReaPlugs\reagate-standalone.dll',
    [double[]]$Release = @(0.02, 0.04, 0.06, 0.08, 0.1, 0.15),
    [double]$Hold = 0.1,
    [double]$Thresh = 0.0005,
    # alternative chain file to use as the base instead of the live micMini.txt; with -AsIs it is benched unchanged
    [string]$ChainFile,
    [switch]$AsIs
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'
$work = Join-Path (Split-Path -Parent $PSScriptRoot) 'bench'
New-Item -ItemType Directory -Path $work -Force | Out-Null

$src = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

public static class WavBench
{
    static byte[] F(float x) { return BitConverter.GetBytes(x); }
    static byte[] I(int x) { return BitConverter.GetBytes(x); }
    static byte[] S(short x) { return BitConverter.GetBytes(x); }

    // mono 32-bit float WAV: noise floor at -80 dBFS + tone bursts (two sines) of different levels
    public static void WriteTest(string path, int rate)
    {
        MemoryStream ms = new MemoryStream(); BinaryWriter w = new BinaryWriter(ms);
        double total = 9.0; int n = (int)(rate * total);
        w.Write(Encoding.ASCII.GetBytes("RIFF")); w.Write(38 + n * 4); w.Write(Encoding.ASCII.GetBytes("WAVE"));
        w.Write(Encoding.ASCII.GetBytes("fmt ")); w.Write(18); w.Write((short)3); w.Write((short)1); w.Write(rate); w.Write(rate * 4); w.Write((short)4); w.Write((short)32); w.Write((short)0);
        w.Write(Encoding.ASCII.GetBytes("data")); w.Write(n * 4);
        Random rng = new Random(12345);
        for (int i = 0; i < n; i++)
        {
            double t = i / (double)rate;
            double amp = 0;
            if (t >= 1.0 && t < 2.0) amp = 0.05;        // loud  (about -26 dBFS RMS)
            if (t >= 3.0 && t < 4.0) amp = 0.0015;      // quiet (about -41 dBFS RMS)
            if (t >= 5.0 && t < 6.0) amp = 0.05;
            double noise = (rng.NextDouble() * 2 - 1) * 0.00005;   // -80 dBFS peak-ish, close to the mic's own floor
            double s = amp * (Math.Sin(2 * Math.PI * 523.25 * t) + Math.Sin(2 * Math.PI * 783.99 * t)) + noise;
            w.Write((float)s);
        }
        File.WriteAllBytes(path, ms.ToArray());
    }

    public static string[] Analyze(string path, int rate)
    {
        byte[] b = File.ReadAllBytes(path);
        int pos = 12, tag = 0, ch = 0, bits = 0, dataOff = -1, dataLen = 0;
        while (pos + 8 <= b.Length)
        {
            string id = Encoding.ASCII.GetString(b, pos, 4); int len = BitConverter.ToInt32(b, pos + 4);
            if (id == "fmt ") { tag = BitConverter.ToUInt16(b, pos + 8); ch = BitConverter.ToUInt16(b, pos + 10); bits = BitConverter.ToUInt16(b, pos + 22); }
            if (id == "data") { dataOff = pos + 8; dataLen = len; break; }
            pos += 8 + len + (len & 1);
        }
        if (dataOff < 0) return new string[] { "no data chunk in output" };
        int frameBytes = ch * bits / 8; int frames = dataLen / frameBytes;
        List<string> lines = new List<string>();
        lines.Add("output: " + ch + " ch, tag " + tag + ", " + bits + "-bit, " + frames + " frames");
        int win = rate / 10; int nw = frames / win; double[] rms = new double[nw];
        for (int k = 0; k < nw; k++)
        {
            double sum = 0; int cnt = 0;
            for (int i = k * win; i < (k + 1) * win; i++)
            {
                double v = 0; int off = dataOff + i * frameBytes;
                if (tag == 3 && bits == 32) v = BitConverter.ToSingle(b, off);
                else if (bits == 16) v = BitConverter.ToInt16(b, off) / 32768.0;
                else if (tag == 0xFFFE && bits == 32) v = BitConverter.ToSingle(b, off);
                sum += v * v; cnt++;
            }
            rms[k] = cnt > 0 ? Math.Sqrt(sum / cnt) : 0;
        }
        Func<int, int, double> R = (a, c) => { double s = 0; int m = 0; for (int k = a; k < c && k < nw; k++) { s += rms[k] * rms[k]; m++; } return m > 0 ? Math.Sqrt(s / m) : 0; };
        Func<double, string> D = x => x > 1e-12 ? (20 * Math.Log10(x)).ToString("0.0") : "-inf";
        Func<int, string> Close = (from) => { for (int k = from; k < nw; k++) if (rms[k] < 1e-6) return "+" + (k - from) / 10.0 + " s"; return "never"; };
        lines.Add("  start floor (0.1-1.0 s)     : " + D(R(1, 10)).PadLeft(6) + " dBFS");
        lines.Add("  loud tone  (1.3-2.0 s)      : " + D(R(13, 20)).PadLeft(6) + " dBFS   first 100 ms of burst: " + D(rms[10]).PadLeft(6) + " dBFS");
        lines.Add("  closed after loud tone      : " + Close(20));
        lines.Add("  quiet tone (3.3-4.0 s)      : " + D(R(33, 40)).PadLeft(6) + " dBFS");
        lines.Add("  closed after quiet tone     : " + Close(40));
        lines.Add("  loud tone  (5.3-6.0 s)      : " + D(R(53, 60)).PadLeft(6) + " dBFS");
        lines.Add("  closed after loud tone 2    : " + Close(60));
        StringBuilder cs = new StringBuilder("  gain after loud tone, 100 ms steps:");
        for (int k = 20; k < 34 && k < nw; k++) cs.Append(' ').Append(D(rms[k]));
        lines.Add(cs.ToString());
        StringBuilder sb = new StringBuilder("  per 100 ms (dBFS):");
        for (int k = 0; k < nw; k++) { if (k % 15 == 0) sb.Append("\n   ").Append((k / 10.0).ToString("0.0").PadLeft(3)).Append("s "); sb.Append(D(rms[k]).PadLeft(7)); }
        lines.Add(sb.ToString());
        return lines.ToArray();
    }
}
'@
Add-Type -TypeDefinition $src -Language CSharp

$test = Join-Path $work 'gate-test.wav'
$out = Join-Path $work 'gate-out.wav'
[WavBench]::WriteTest($test, 48000)
"test signal: $test"

$raw = [IO.File]::ReadAllBytes($MicConfig)
$text = [Text.Encoding]::UTF8.GetString($raw)
if ($ChainFile) { $text = ([IO.File]::ReadAllText($ChainFile, [Text.Encoding]::UTF8)) -replace "`r?`n", "`r`n" }
$tail = 'Hipass 0 Pre-open 0.011227 Attack 0.0127353 Lowpass 1 AudIn 0 Dry 3.16228e-8 Wet 1 Noise 3.16228e-8 PreviewF 0 Usemidi 0 MidiNote 0.543307 MidiChan 0 InvrtWet 0'
$lib = 'VSTPlugin: Library "' + $Vst + '" SignIn 0 '
$inv = [Globalization.CultureInfo]::InvariantCulture
$variants = [ordered]@{}
$hc = $Hold.ToString($inv); $tc = $Thresh.ToString('0.#######', $inv)
foreach ($r in $Release) {
    $rc = $r.ToString($inv)
    $variants["Hold $hc / Release $rc / Thresh $tc"] = $lib + "Thresh $tc Hold $hc Release $rc Hystrsis 1 `"RMS size`" 0 " + $tail
}
if ($AsIs) {
    if (-not $ChainFile) { throw '-AsIs needs -ChainFile' }
    $variants = [ordered]@{ ([IO.Path]::GetFileName($ChainFile)) = $null }    # $null = bench the file unchanged
}
$eap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'     # Benchmark writes its errors to stderr; handle them below instead of aborting
try {
    foreach ($name in $variants.Keys) {
        $line = $variants[$name]
        if ($null -eq $line) { $t = $text }
        elseif ($line -eq '') { $t = [regex]::Replace($text, '(?m)^VSTPlugin:.*\r?\n', '') }
        else { $t = [regex]::Replace($text, '(?m)^VSTPlugin:.*$', [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $line }) }
        if ($line -and $t -eq $text) { throw "no VSTPlugin line found in $MicConfig" }
        [IO.File]::WriteAllText($MicConfig, $t, (New-Object Text.UTF8Encoding $false))
        Remove-Item -LiteralPath $out -ErrorAction SilentlyContinue
        $log = & $Bench -i $test -o $out --devicename USB.MIC --connectionname USB.MIC --guid $Guid --nopause -v 2>&1
        "=== $name ==="
        $log | Where-Object { $_ -match 'rror|arning|VST|plugin|config' } | ForEach-Object { '   [bench] ' + $_ }
        if (Test-Path -LiteralPath $out) { [WavBench]::Analyze($out, 48000) | Where-Object { $_ -notmatch 'per 100 ms' -and $_ -notmatch '^\s+[\d.]+s ' } | ForEach-Object { '  ' + $_ } }
        else { '   no output file produced' }
    }
} finally {
    [IO.File]::WriteAllBytes($MicConfig, $raw)
    $ErrorActionPreference = $eap
    'micMini.txt restored.'
}
