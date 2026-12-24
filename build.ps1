<#
  Builds OpenTune.exe from source with the C# compiler that ships with Windows (.NET Framework 4) - no downloads.
  Usage: powershell -ExecutionPolicy Bypass -File build.ps1
#>
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
Add-Type -AssemblyName System.Drawing

$csc = Get-Item "$env:windir\Microsoft.NET\Framework*\v4.0.30319\csc.exe" | Select-Object -Last 1 -ExpandProperty FullName   # 32-bit, 64-bit or Arm
if (-not $csc) { throw '.NET Framework 4 compiler not found.' }
New-Item -ItemType Directory build -Force | Out-Null

# --- Icon: lightning bolt on a blue rounded square, PNG-compressed .ico with 4 sizes ---
function New-IconPng([int]$size) {
  $bmp = New-Object Drawing.Bitmap $size, $size
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'; $g.Clear([Drawing.Color]::Transparent)
  $f = $size / 256.0
  $path = New-Object Drawing.Drawing2D.GraphicsPath
  $r = 56 * $f; $w = 240 * $f; $o = 8 * $f
  $path.AddArc($o, $o, $r, $r, 180, 90); $path.AddArc($o + $w - $r, $o, $r, $r, 270, 90)
  $path.AddArc($o + $w - $r, $o + $w - $r, $r, $r, 0, 90); $path.AddArc($o, $o + $w - $r, $r, $r, 90, 90); $path.CloseFigure()
  $bg = New-Object Drawing.Drawing2D.LinearGradientBrush ([Drawing.PointF]::new(0, 0)), ([Drawing.PointF]::new($size, $size)),
        ([Drawing.Color]::FromArgb(255, 72, 132, 255)), ([Drawing.Color]::FromArgb(255, 26, 63, 160))
  $g.FillPath($bg, $path)
  $bolt = @(@(148, 22), @(62, 142), @(120, 142), @(102, 234), @(194, 108), @(136, 108), @(166, 22)) |
          ForEach-Object { [Drawing.PointF]::new($_[0] * $f, $_[1] * $f) }
  $g.FillPolygon([Drawing.Brushes]::White, [Drawing.PointF[]]$bolt)
  $ms = New-Object IO.MemoryStream; $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose(); , $ms.ToArray()
}
$sizes = 256, 48, 32, 16
$pngs = foreach ($s in $sizes) { , (New-IconPng $s) }
$ico = New-Object IO.MemoryStream; $bw = New-Object IO.BinaryWriter $ico
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)   # ICONDIR
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {                                       # ICONDIRENTRY per size
  $dim = if ($sizes[$i] -ge 256) { 0 } else { $sizes[$i] }
  $bw.Write([byte]$dim); $bw.Write([byte]$dim); $bw.Write([byte]0); $bw.Write([byte]0)
  $bw.Write([uint16]1); $bw.Write([uint16]32); $bw.Write([uint32]$pngs[$i].Length); $bw.Write([uint32]$offset)
  $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $bw.Write([byte[]]$p) }
$bw.Flush(); [IO.File]::WriteAllBytes((Join-Path $PSScriptRoot 'build\OpenTune.ico'), $ico.ToArray())

# --- Manifest: always run as admin (shows the UAC shield on the icon) ---
@'
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <assemblyIdentity version="1.2.0.0" name="OpenTune.Launcher"/>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v2">
    <security><requestedPrivileges xmlns="urn:schemas-microsoft-com:asm.v3">
      <requestedExecutionLevel level="requireAdministrator" uiAccess="false"/>
    </requestedPrivileges></security>
  </trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application><supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/></application>
  </compatibility>
</assembly>
'@ | Set-Content build\app.manifest -Encoding UTF8

# --- Refuse to ship a broken script ---
$test = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\OpenTune.ps1 -SelfTest
if ($LASTEXITCODE) { $test; throw 'Self-test failed - not building.' }
$test | Select-Object -First 1

& $csc /nologo /target:winexe /optimize+ /out:OpenTune.exe /win32icon:build\OpenTune.ico /win32manifest:build\app.manifest `
       /resource:OpenTune.ps1,OpenTune.ps1 /reference:System.Windows.Forms.dll Launcher.cs
if ($LASTEXITCODE) { throw 'Compile failed.' }
$h = (Get-FileHash OpenTune.exe -Algorithm SHA256).Hash
Write-Host "Built OpenTune.exe ($([math]::Round((Get-Item OpenTune.exe).Length / 1KB)) KB)  SHA256 $h"
