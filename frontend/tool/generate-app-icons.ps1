# Reproducible storefront mark matching the application's Material storefront icon.
Add-Type -AssemblyName System.Drawing
$webRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../web'))
$androidRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../android/app/src/main/res'))
$densities = @{48='mdpi';72='hdpi';96='xhdpi';144='xxhdpi';192='xxxhdpi'}
foreach ($size in @(48, 72, 96, 144, 192, 512)) {
    $bitmap = New-Object Drawing.Bitmap($size, $size)
    $graphics = [Drawing.Graphics]::FromImage($bitmap)
    $graphics.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $graphics.ScaleTransform($size / 512.0, $size / 512.0)
    $blue = New-Object Drawing.SolidBrush([Drawing.ColorTranslator]::FromHtml('#2A55C4'))
    $light = New-Object Drawing.SolidBrush([Drawing.ColorTranslator]::FromHtml('#BDD0FA'))
    $white = [Drawing.Brushes]::White
    $graphics.FillRectangle($blue, 0, 0, 512, 512)
    $graphics.FillRectangle($white, 140, 232, 232, 140)
    $graphics.FillRectangle($blue, 174, 264, 68, 108)
    $graphics.FillRectangle($light, 268, 266, 70, 58)
    $points = [Drawing.PointF[]]@((New-Object Drawing.PointF(151, 154)), (New-Object Drawing.PointF(361, 154)), (New-Object Drawing.PointF(390, 221)), (New-Object Drawing.PointF(122, 221)))
    $graphics.FillPolygon($white, $points)
    foreach ($x in @(122, 189, 256, 323)) {
        $graphics.FillEllipse($white, $x, 196, 67, 50)
    }
    $graphics.FillRectangle($light, 151, 145, 210, 14)
    if ($size -eq 48) {
        $bitmap.Save((Join-Path $webRoot 'favicon.png'), [Drawing.Imaging.ImageFormat]::Png)
    } elseif ($size -in @(192,512)) {
        $bitmap.Save((Join-Path $webRoot "icons/Icon-$size.png"), [Drawing.Imaging.ImageFormat]::Png)
        $bitmap.Save((Join-Path $webRoot "icons/Icon-maskable-$size.png"), [Drawing.Imaging.ImageFormat]::Png)
    }
    if ($densities.ContainsKey($size)) {
        $target = Join-Path $androidRoot "mipmap-$($densities[$size])/ic_launcher.png"
        $bitmap.Save($target, [Drawing.Imaging.ImageFormat]::Png)
    }
    $graphics.Dispose(); $bitmap.Dispose(); $blue.Dispose(); $light.Dispose()
}
