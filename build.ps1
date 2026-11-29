# Builds "MicMini Settings" with the C# compiler that ships with Windows (.NET Framework 4.8, C# 5).
#   build.ps1            -> build\MicMiniSettings.exe (window app) and build\MicMiniSettings.tests.exe (console build for --selftest / --render)
#   build.ps1 -Deploy    -> also copies the window app to %LOCALAPPDATA%\Programs\MicMiniSettings
# ASCII-only on purpose: Windows PowerShell 5.1 reads BOM-less scripts as ANSI.
param([switch]$Deploy)
$ErrorActionPreference = 'Stop'
# csc is started with /utf8output, so decode its messages as UTF-8
[Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
$here = $PSScriptRoot
$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $csc)) { throw "compiler not found: $csc" }
$build = Join-Path $here 'build'
New-Item -ItemType Directory -Path $build -Force | Out-Null

$icon = Join-Path $here 'app.ico'
if (-not (Test-Path -LiteralPath $icon)) { & (Join-Path $here 'make-icon.ps1') -OutputPath $icon }

# csc reads its options from a response file, so paths with spaces need no extra quoting
$sources = @(Get-ChildItem -LiteralPath $here -Filter *.cs | Sort-Object Name | ForEach-Object { $_.FullName })
if ($sources.Count -eq 0) { throw 'no sources' }
function New-Rsp([string]$target, [string]$outExe) {
    $lines = @('/nologo', '/optimize+', '/warn:1', '/codepage:65001', '/utf8output', '/platform:anycpu', "/target:$target",
        "/out:$outExe", "/win32manifest:$(Join-Path $here 'app.manifest')", "/win32icon:$icon",
        '/r:System.dll', '/r:System.Core.dll', '/r:System.Drawing.dll', '/r:System.Windows.Forms.dll', '/r:System.ServiceProcess.dll') + $sources
    $rsp = Join-Path $build ("$target.rsp")
    [IO.File]::WriteAllLines($rsp, $lines, (New-Object Text.UTF8Encoding $false))
    return $rsp
}

$app = Join-Path $build 'MicMiniSettings.exe'
$tests = Join-Path $build 'MicMiniSettings.tests.exe'
Remove-Item -LiteralPath $app, $tests -ErrorAction SilentlyContinue
& $csc "@$(New-Rsp 'winexe' $app)"
if ($LASTEXITCODE -ne 0) { throw "build failed (winexe), exit $LASTEXITCODE" }
& $csc "@$(New-Rsp 'exe' $tests)"
if ($LASTEXITCODE -ne 0) { throw "build failed (console build), exit $LASTEXITCODE" }
"built: $app ($((Get-Item -LiteralPath $app).Length) bytes)"

if ($Deploy) {
    $dest = Join-Path $env:LOCALAPPDATA 'Programs\MicMiniSettings'
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    Copy-Item -LiteralPath $app -Destination (Join-Path $dest 'MicMiniSettings.exe') -Force
    "deployed: $(Join-Path $dest 'MicMiniSettings.exe')"
}
