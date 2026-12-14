# Package the approved transparent artwork as a multi-resolution Windows resource.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$inputImage = [Drawing.Image]::FromFile((Join-Path $PSScriptRoot 'Artwork\Reparo.png'))
$sizes = @(16,20,24,32,40,48,64,128,256)
$frames = [Collections.Generic.List[byte[]]]::new()
try {
    foreach ($size in $sizes) {
        $surface = [Drawing.Bitmap]::new($size,$size)
        $dc = [Drawing.Graphics]::FromImage($surface)
        $buffer = [IO.MemoryStream]::new()
        try {
            $dc.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $dc.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
            $factor = $size / [Math]::Max($inputImage.Width,$inputImage.Height)
            $w = [int]($inputImage.Width * $factor)
            $h = [int]($inputImage.Height * $factor)
            $dc.DrawImage($inputImage,[Drawing.Rectangle]::new(($size-$w)/2,($size-$h)/2,$w,$h))
            $surface.Save($buffer,[Drawing.Imaging.ImageFormat]::Png)
            $frames.Add($buffer.ToArray())
        } finally { $buffer.Dispose(); $dc.Dispose(); $surface.Dispose() }
    }
} finally { $inputImage.Dispose() }
$writer = [IO.BinaryWriter]::new([IO.File]::Create((Join-Path $PSScriptRoot 'Artwork\Reparo.ico')))
try {
    $writer.Write([uint16]0)
    $writer.Write([uint16]1)
    $writer.Write([uint16]$sizes.Count)
    $offset = 6 + 16*$sizes.Count
    for ($i=0; $i -lt $sizes.Count; $i++) {
        $writer.Write([byte]($sizes[$i] % 256))
        $writer.Write([byte]($sizes[$i] % 256))
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]32)
        $writer.Write([int]$frames[$i].Length)
        $writer.Write([int]$offset)
        $offset += $frames[$i].Length
    }
    foreach ($frame in $frames) { $writer.Write([byte[]]$frame) }
} finally { $writer.Dispose() }
