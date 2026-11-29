# OFFLINE BENCH: validate every kind of edit the settings app will write into micMini.txt.
# Each variant is written to the live file, benched silently via Benchmark.exe (scripts 28/29), then the
# original file bytes are restored in finally{}.
param(
    [string]$Live = 'C:\Program Files\EqualizerAPO\config\micMini.txt'
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$scripts = $PSScriptRoot
$utf8 = New-Object Text.UTF8Encoding $false
$raw = [IO.File]::ReadAllBytes($Live)
$orig = [Text.Encoding]::UTF8.GetString($raw)

function Gate-Line([string]$t) { return [regex]::Match($t, '(?m)^(#\s*)?VSTPlugin:.*$').Value }
function Run-Gate {
    & (Join-Path $scripts '28-bench-gate.ps1') -ChainFile $Live -AsIs 2>&1 |
        Where-Object { $_ -match 'start floor|loud tone  \(1|quiet tone|closed after loud tone  ' } | ForEach-Object { '      ' + $_.Trim() }
}
function Run-LowCut([int]$hz) {
    & (Join-Path $scripts '29-bench-lowcut.ps1') -HpHz $hz 2>&1 |
        Where-Object { $_ -match '^\s+(30|50|100|150|200|1000)\s' } | ForEach-Object { '      Hz/measured/ideal ' + ($_ -replace '\s+', ' ').Trim() }
}
$variants = [ordered]@{}
$v = [regex]::Replace($orig, '(?m)^Preamp:\s*[-+]?\d+(?:[.,]\d+)?\s*dB\s*$', 'Preamp: +2.5 dB'); $variants['Preamp +2.5 dB (expect loud tone -23.5)'] = @{ t = $v; gate = $true }
$v = [regex]::Replace($orig, '(?m)^Preamp:\s*[-+]?\d+(?:[.,]\d+)?\s*dB\s*$', 'Preamp: -7.5 dB'); $variants['Preamp -7.5 dB (expect -33.5)'] = @{ t = $v; gate = $true }
$v = [regex]::Replace($orig, '(?m)^Filter\s+1:\s*(?:ON|OFF)\s+HP\s+Fc\s*\d+\s*Hz\s*$', 'Filter 1: OFF HP Fc 100 Hz'); $variants['low cut OFF (expect 30 Hz at 0.0 dB)'] = @{ t = $v; gate = $true; low = 100 }
$v = [regex]::Replace($orig, '(?m)^Filter\s+1:\s*(?:ON|OFF)\s+HP\s+Fc\s*\d+\s*Hz\s*$', 'Filter 1: ON HP Fc 150 Hz'); $variants['low cut 150 Hz (expect -13.0 at 100 Hz)'] = @{ t = $v; low = 150 }
$g = Gate-Line $orig; $v = $orig.Replace($g, '# ' + $g); $variants['gate commented out (expect start floor about -80)'] = @{ t = $v; gate = $true }
$g = Gate-Line $orig; $v = $orig.Replace($g, [regex]::Replace($g, 'Thresh\s+\S+', 'Thresh 0.01')); $variants['Thresh 0.01 = -40 dBFS (expect quiet tone gated)'] = @{ t = $v; gate = $true }
$g = Gate-Line $orig; $v = $orig.Replace($g, [regex]::Replace($g, 'Release\s+\S+', 'Release 0.15')); $variants['Release 0.15 (expect close +0.7 s)'] = @{ t = $v; gate = $true }
$g = Gate-Line $orig; $v = $orig.Replace($g, [regex]::Replace($g, 'Release\s+\S+', 'Release 0.02')); $variants['Release 0.02 (expect close +0.2 s)'] = @{ t = $v; gate = $true }
$g = [regex]::Match($orig, '(?m)^#\s*VSTPlugin:.*$').Value
$g0 = Gate-Line $orig; $v = $orig.Replace('# ' + $g0, $g0); $variants['gate un-commented (back to normal: floor -inf, close +0.4 s)'] = @{ t = $v; gate = $true }

try {
    foreach ($name in $variants.Keys) {
        $x = $variants[$name]
        if ($x.t -eq $orig) { "=== $name ==="; '   EDIT DID NOT CHANGE THE FILE (regex did not match)'; continue }
        [IO.File]::WriteAllText($Live, $x.t, $utf8)
        Start-Sleep -Milliseconds 800
        "=== $name ==="
        if ($x.gate) { Run-Gate }
        if ($x.low) { Run-LowCut $x.low }
    }
} finally {
    [IO.File]::WriteAllBytes($Live, $raw)
    'live micMini.txt restored: ' + ([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($Live)) -eq $orig)
}
