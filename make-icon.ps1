# Draws the application icon (a white microphone on a teal rounded square) and writes it as app.ico.
# ASCII-only on purpose: Windows PowerShell 5.1 reads BOM-less scripts as ANSI.
param([string]$OutputPath = (Join-Path $PSScriptRoot 'app.ico'))
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function New-RoundedPath([Drawing.RectangleF]$r, [single]$radius) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $d = $radius * 2
    $p.AddArc($r.X, $r.Y, $d, $d, 180, 90)
    $p.AddArc($r.Right - $d, $r.Y, $d, $d, 270, 90)
    $p.AddArc($r.Right - $d, $r.Bottom - $d, $d, $d, 0, 90)
    $p.AddArc($r.X, $r.Bottom - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return , $p     # GraphicsPath is enumerable: keep it as one object
}

# Draws one frame and returns its PNG bytes. The caller casts the output to [byte[]] because PowerShell
# unrolls an array returned from a function into the pipeline.
function New-Frame([int]$size) {
    $bmp = New-Object Drawing.Bitmap($size, $size, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.Clear([Drawing.Color]::Transparent)
    $u = [single]($size / 256.0)
    $teal = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(255, 17, 98, 128))
    $bg = New-RoundedPath ([Drawing.RectangleF]::new(6 * $u, 6 * $u, 244 * $u, 244 * $u)) (58 * $u)
    $g.FillPath($teal, $bg)
    $capsule = New-RoundedPath ([Drawing.RectangleF]::new(104 * $u, 42 * $u, 48 * $u, 108 * $u)) (24 * $u)
    $g.FillPath([Drawing.Brushes]::White, $capsule)
    $pen = New-Object Drawing.Pen([Drawing.Color]::White, ([single](17 * $u)))
    $pen.StartCap = [Drawing.Drawing2D.LineCap]::Round
    $pen.EndCap = [Drawing.Drawing2D.LineCap]::Round
    $g.DrawArc($pen, [single](66 * $u), [single](82 * $u), [single](124 * $u), [single](112 * $u), [single]0, [single]180)
    $g.DrawLine($pen, [single](128 * $u), [single](194 * $u), [single](128 * $u), [single](212 * $u))
    $g.DrawLine($pen, [single](90 * $u), [single](213 * $u), [single](166 * $u), [single](213 * $u))
    $pen.Dispose(); $teal.Dispose(); $bg.Dispose(); $capsule.Dispose(); $g.Dispose()
    $ms = New-Object IO.MemoryStream
    $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    $png = $ms.ToArray()
    $ms.Dispose()
    return , $png
}

# ICO container with PNG-compressed frames (supported since Windows Vista)
[int[]]$sizes = 16, 24, 32, 48, 64, 256
$frames = New-Object 'System.Collections.Generic.List[byte[]]'
foreach ($s in $sizes) {
    [byte[]]$png = New-Frame $s
    if ($png.Length -lt 50) { throw "frame $s came out empty ($($png.Length) bytes)" }
    $frames.Add($png)
}
$out = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter($out)
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Length)
$offset = 6 + 16 * $sizes.Length
for ($i = 0; $i -lt $sizes.Length; $i++) {
    $len = $frames[$i].Length
    $w.Write([byte]$(if ($sizes[$i] -ge 256) { 0 } else { $sizes[$i] }))
    $w.Write([byte]0); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]$len)
    $w.Write([uint32]$offset)
    $offset += $len
}
foreach ($png in $frames) { $w.Write($png) }
$w.Flush()
[IO.File]::WriteAllBytes($OutputPath, $out.ToArray())
"wrote $OutputPath ($($out.Length) bytes; frames: $(($frames | ForEach-Object { $_.Length }) -join ', '))"
