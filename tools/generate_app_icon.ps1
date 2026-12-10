param()
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Drawing.Common
function Write-Icon([string]$path,[int]$size) {
  New-Item -ItemType Directory -Force (Split-Path $path -Parent) | Out-Null
  $bmp=[Drawing.Bitmap]::new($size,$size,[Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g=[Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode=[Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $g.PixelOffsetMode=[Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $g.ScaleTransform($size/1024.0,$size/1024.0)
  $rect=[Drawing.Rectangle]::new(0,0,1024,1024)
  $bg=[Drawing.Drawing2D.LinearGradientBrush]::new($rect,[Drawing.Color]::FromArgb(255,102,88,245),[Drawing.Color]::FromArgb(255,53,70,200),45.0)
  $g.FillRectangle($bg,$rect)
  $bubble=[Drawing.Drawing2D.GraphicsPath]::new()
  $bubble.AddLine(353,180,671,180); $bubble.AddArc(564,180,214,214,270,90)
  $bubble.AddLine(778,287,778,572); $bubble.AddArc(564,465,214,214,0,90)
  $bubble.AddLine(671,679,475,679); $bubble.AddLine(475,679,310,813)
  $bubble.AddBezier(310,813,289,830,259,814,259,785); $bubble.AddLine(259,785,259,679)
  $bubble.AddBezier(259,679,251,676,246,673,246,669); $bubble.AddLine(246,669,246,287)
  $bubble.AddArc(246,180,214,214,180,90); $bubble.CloseFigure()
  $white=[Drawing.SolidBrush]::new([Drawing.Color]::White); $g.FillPath($white,$bubble)
  foreach($n in @(@(380,434,45,81,79,224),@(512,434,45,39,199,181),@(644,434,45,81,79,224))) {
    $brush=[Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(255,$n[3],$n[4],$n[5])); $g.FillEllipse($brush,[single]($n[0]-$n[2]),[single]($n[1]-$n[2]),[single]($n[2]*2),[single]($n[2]*2)); $brush.Dispose()
  }
  $pen=[Drawing.Pen]::new([Drawing.Color]::FromArgb(255,217,221,251),24); $pen.StartCap=[Drawing.Drawing2D.LineCap]::Round; $pen.EndCap=[Drawing.Drawing2D.LineCap]::Round
  $g.DrawArc($pen,352,485,320,166,20,140)
  $bmp.Save($path,[Drawing.Imaging.ImageFormat]::Png)
  $pen.Dispose();$white.Dispose();$bubble.Dispose();$bg.Dispose();$g.Dispose();$bmp.Dispose()
}
$android=Join-Path $project 'android/app/src/main/res'
foreach($d in @(@('mipmap-mdpi',48),@('mipmap-hdpi',72),@('mipmap-xhdpi',96),@('mipmap-xxhdpi',144),@('mipmap-xxxhdpi',192))) { Write-Icon (Join-Path (Join-Path $android $d[0]) 'ic_launcher.png') $d[1] }
$manifestPath=Join-Path $project 'ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json'
$manifest=Get-Content $manifestPath -Raw | ConvertFrom-Json
foreach($entry in $manifest.images){$pts=[double]($entry.size -split 'x')[0];$scale=[double]($entry.scale.TrimEnd('x'));Write-Icon (Join-Path (Split-Path $manifestPath -Parent) $entry.filename) ([int][Math]::Round($pts*$scale))}
Write-Host 'Generated new chat AI icons.'
