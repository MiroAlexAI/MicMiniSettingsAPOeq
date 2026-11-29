# Silent A/B bench of the equalizer: measures the live chain (with the user's low cut) and then the same
# chain with a temporary "Filter 2: ON PK Fc 125 Hz Gain +6 dB Q 0.80" line, and prints the difference per
# frequency. The live file bytes are restored afterwards.
param([string]$Live = 'C:\Program Files\EqualizerAPO\config\micMini.txt')
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$utf8 = New-Object Text.UTF8Encoding $false
$raw = [IO.File]::ReadAllBytes($Live)
try {
    $S = 'C:\Users\User13\.zcode\workspace\d3769e72-1bcc-453c-994d-872a310ee071\mic-audio\scripts'
    function Run-LowCut([int]$hz) {
        & (Join-Path $S '29-bench-lowcut.ps1') -HpHz $hz 2>&1 |
            Where-Object { $_ -match '^\s+\d+\s+[-\d]' } | ForEach-Object { ($_ -replace '\s+', ' ').Trim() -replace ' dB.*$', '' }
    }
    $base = Run-LowCut 150
    $text = [Text.Encoding]::UTF8.GetString($raw)
    $withEq = $text -replace "(?m)^(Preamp:)", "Filter 2: ON PK Fc 125 Hz Gain +6.0 dB Q 0.80`r`n`$1"
    if ($withEq -eq $text) { throw 'no Preamp line found' }
    [IO.File]::WriteAllText($Live, $withEq, $utf8)
    Start-Sleep -Milliseconds 500
    $eq = Run-LowCut 150

    "freq(Hz)   base dB   with EQ +6 dB @ 125 Hz   difference"
    foreach ($b in $base) {
        $e = $eq | Where-Object { $_ -like ($b -replace ' .*', '*') } | Select-Object -First 1
        if (-not $e) { continue }
        $bf = [double]($b -replace ' .*', ''); $bd = [double]($b -replace '^.* ', ''); $ed = [double]($e -replace '^.* ', '')
        '{0,7}   {1,7}   {2,7}   {3,7}' -f $bf, $bd, $ed, [Math]::Round($ed - $bd, 1)
    }
} finally {
    [IO.File]::WriteAllBytes($Live, $raw)
    'live micMini.txt restored.'
}
