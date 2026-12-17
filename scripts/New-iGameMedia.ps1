#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Source,
    [Parameter(Mandatory)][string]$Destination,
    [ValidateSet('Contain','Crop')][string]$Fit='Contain',
    [string]$Preview,
    [ValidateSet('480x80','480x128','240x128','800x216')][string]$Canvas,
    [string]$Runtime="$env:LOCALAPPDATA\igame-control\2.0.0.85"
)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
. "$PSScriptRoot\Runtime.ps1"
. "$PSScriptRoot\Media.ps1"
$src=Get-Item -LiteralPath (Get-LocalPath $Source)
$out=Get-LocalPath $Destination
if (Test-Path -LiteralPath $out) {throw 'Choose a new output path.'}
if ($src.Length -gt 33554432 -or $src.Extension -notin '.png','.bmp','.jpg','.jpeg','.gif') {throw 'Use a local PNG, JPEG, BMP or prepared GIF.'}
$animated=$src.Extension -eq '.gif'
if ($Canvas) {
    if ($animated -or $Preview -or [IO.Path]::GetExtension($out) -ne '.png') {
        throw 'Canvas needs a still image and a new PNG destination. Omit -Preview.'
    }
    $size=$Canvas -split 'x'
    $image=[Drawing.Image]::FromFile($src.FullName)
    try {
        if ($image.Width*$image.Height -gt 40000000) {throw 'Resize the image first.'}
        $render=New-PanelCanvas $image $Fit $size[0] $size[1]
        try {
            $png=[IO.File]::Open($out,'CreateNew','Write','None')
            try { $render.Save($png,[Drawing.Imaging.ImageFormat]::Png) } finally { $png.Dispose() }
        } finally { $render.Dispose() }
    } finally { $image.Dispose() }
    [pscustomobject]@{Path=$out; Canvas=$Canvas; PreviewOnly=$true; Uploadable=$false} | ConvertTo-Json
    return
}
if ($Preview) {
    $Preview=Get-LocalPath $Preview
    if ($animated -or [IO.Path]::GetExtension($Preview) -ne '.png' -or (Test-Path -LiteralPath $Preview)) {
        throw 'For a still image, choose an unused .png preview path. For GIF preview, use the original GIF.'
    }
}
$ext=if ($animated) {'.savi'} else {'.bmp'}
if ([IO.Path]::GetExtension($out) -ne $ext) {throw "Output must end in $ext"}
$image=[Drawing.Image]::FromFile($src.FullName)
try {
    if ($animated) {
        if ($src.Length -gt 2000000 -or $image.Width -ne 480 -or $image.Height -ne 80 -or
            $image.RawFormat.Guid -ne [Drawing.Imaging.ImageFormat]::Gif.Guid) {throw 'Use a 480x80 GIF up to 2 MB.'}
        $count=$image.GetFrameCount([Drawing.Imaging.FrameDimension]::Time)
        if ($count -lt 2 -or $count -gt 600 -or $image.PropertyIdList -notcontains 0x5100) { throw 'Use a short, timed GIF.' }
        $delays=$image.GetPropertyItem(0x5100).Value
        $duration=0.0
        for ($i=0; $i -lt $count; $i++) {
            $delay=[BitConverter]::ToUInt32($delays,4*$i)
            if ($delay -lt 2) {throw 'Use frame durations of at least 20 ms.'}
            $duration+=$delay/100.0
        }
        if ($duration -gt 10.001) {throw 'Shorten this clip to 10 seconds or less.'}
    } else {
        if ($image.Width*$image.Height -gt 40000000) { throw 'Resize the image first.' }
        $bytes=ConvertTo-LcdBitmap $image $Fit
    }
} finally { $image.Dispose() }
if ($animated) {
    $runtimePath=(Get-LocalPath $Runtime).TrimEnd('\')
    Assert-Runtime $runtimePath
    $job=New-PrivateWorkDirectory
    try {
        $rel='SAVIConverter\'
        $map=Get-ComponentMap
        foreach($name in $map.Keys | Where-Object { $_.StartsWith($rel) }) {
            $copy=Join-Path $job $name.Substring($rel.Length)
            $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($copy))
            [IO.File]::Copy((Join-Path $runtimePath $name),$copy)
            Assert-Digest $copy $map[$name]
        }
        [IO.File]::Copy($src.FullName,"$job\input.gif")
        $previousPath=$env:PATH
        try {
            $env:PATH="$job\tools;$env:SystemRoot\System32;$env:SystemRoot"
            # The vendor uses an AVI stem for the output name. Its XML reads input.gif.
            $argLine='-input:"'+$job+'\input.avi" -cfg:"'+$job+'\configs\giftosavi.xml"'
            $proc=Start-Process -FilePath "$job\tools\SAVI.exe" -WorkingDirectory $job -ArgumentList $argLine -WindowStyle Hidden -PassThru -Wait
            if ($proc.ExitCode -ne 0) {throw "SAVI encoder failed: $($proc.ExitCode). Check the signed package and local temp path."}
        } finally {$env:PATH=$previousPath}
        $bytes=[IO.File]::ReadAllBytes("$job\Bin\input.savi")
        if([Math]::Abs([BitConverter]::ToUInt32($bytes,16)/60.0-$duration) -gt .15) {throw 'Duration mismatch after encoding.'}
    } finally {Clear-PrivateWorkDirectory $job}
}
if ((Test-LcdPayload $bytes) -ne $animated) {throw 'Wrong media type.'}
$file=[IO.File]::Open($out,'CreateNew','Write','None')
try {$file.Write($bytes,0,$bytes.Length)} finally {$file.Dispose()}
if($Preview) {
    $render=[Drawing.Image]::FromFile($out)
    try {
        $png=[IO.File]::Open($Preview,'CreateNew','Write','None')
        try { $render.Save($png,[Drawing.Imaging.ImageFormat]::Png) } finally { $png.Dispose() }
    } finally { $render.Dispose() }
}
[pscustomobject]@{Path=$out; Bytes=$bytes.Length; Animated=$animated; Preview=$Preview; SHA256=(Get-FileHash -LiteralPath $out).Hash} | ConvertTo-Json
