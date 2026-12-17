# The LCD2 static image is top-down, 16-bit RGB565 with BI_BITFIELDS masks.
function Get-LcdBitmapHeader {
    $ints = @(0x4D42,76866,0,66,40,480,-80,1048577,3,76800,0,0,0,0,63488,2016,31)
    $ms=[IO.MemoryStream]::new()
    $w=[IO.BinaryWriter]::new($ms)
    try {
        $w.Write([uint16]$ints[0])
        foreach($n in $ints[1..16]) { $w.Write([int]$n) }
        return ,$ms.ToArray()
    } finally { $w.Dispose(); $ms.Dispose() }
}

function New-PanelCanvas([Drawing.Image]$Image,[string]$Fit,[int]$Width,[int]$Height) {
    $b=[Drawing.Bitmap]::new($Width,$Height,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $g=[Drawing.Graphics]::FromImage($b)
    try {
        $g.Clear([Drawing.Color]::Black)
        $g.InterpolationMode='HighQualityBicubic'
        $g.PixelOffsetMode='HighQuality'
        $ratio=[Math]::Min($Width/$Image.Width,$Height/$Image.Height)
        if ($Fit -eq 'Crop') { $ratio=[Math]::Max($Width/$Image.Width,$Height/$Image.Height) }
        $w=$ratio*$Image.Width
        $h=$ratio*$Image.Height
        $g.DrawImage($Image,[Drawing.RectangleF]::new(($Width-$w)/2,($Height-$h)/2,$w,$h))
        return $b
    } catch { $b.Dispose(); throw } finally { $g.Dispose() }
}

function ConvertTo-LcdBitmap([Drawing.Image]$Image,[string]$Fit) {
    $b=New-PanelCanvas $Image $Fit 480 80
    try {
        $out=[byte[]]::new(76866)
        (Get-LcdBitmapHeader).CopyTo($out,0)
        $i=66
        for($y=0;$y -lt 80;$y++){
            for($x=0;$x -lt 480;$x++){
                $p=$b.GetPixel($x,$y)
                $v=(([int]$p.R -shr 3) -shl 11) -bor (([int]$p.G -shr 2) -shl 5) -bor ([int]$p.B -shr 3)
                $out[$i++]=($v -band 255)
                $out[$i++]=($v -shr 8)
            }
        }
        return ,$out
    } finally { $b.Dispose() }
}

function Test-LcdPayload([byte[]]$Bytes) {
    if ($Bytes.Length -gt 2000000 -or $Bytes.Length -lt 66) {throw 'Invalid payload length.'}
    if ([Text.Encoding]::ASCII.GetString($Bytes,0,2) -eq 'BM') {
        if ($Bytes.Length -ne 76866 -or [Convert]::ToBase64String($Bytes,0,66) -ne [Convert]::ToBase64String((Get-LcdBitmapHeader))) {
            throw 'Expected a 480x80 top-down RGB565 bitmap made by this skill.'
        }
        return $false
    }
    if ([Text.Encoding]::ASCII.GetString($Bytes,0,4) -ne 'SAVI') {throw 'Unknown payload type.'}
    $first=[BitConverter]::ToUInt32($Bytes,4)
    $n=[BitConverter]::ToUInt32($Bytes,16)
    $jpeg=[BitConverter]::ToUInt32($Bytes,40)
    if ($n -lt 2 -or $n -gt 600 -or [BitConverter]::ToUInt32($Bytes,12) -ne 60 -or
        [BitConverter]::ToUInt32($Bytes,20) -ne $Bytes.Length -or
        $first+[BitConverter]::ToUInt32($Bytes,8) -ne $Bytes.Length -or
        [BitConverter]::ToUInt32($Bytes,32) -ne 48 -or [BitConverter]::ToUInt32($Bytes,36) -lt 4*$n -or
        $jpeg -ne 48+[BitConverter]::ToUInt32($Bytes,36) -or $jpeg+576 -ne $first -or
        [BitConverter]::ToUInt32($Bytes,44) -ne 576 -or $first -ge $Bytes.Length -or
        [BitConverter]::ToString($Bytes,$jpeg,11) -ne 'FF-D8-FF-C0-00-11-08-00-50-01-E0') {
        throw 'Invalid LCD2 SAVI header or unsupported frame count.'
    }
    $seen=@{}
    for ($i=0; $i -lt $n; $i++) {
        $at=[BitConverter]::ToUInt32($Bytes,48+4*$i)
        if ($at -lt $first -or $at+16 -ge $Bytes.Length -or $at%16 -or $Bytes[$at] -ne 255 -or $Bytes[($at+1)] -ne 218) {
            throw "Invalid SAVI frame $i"
        }
        $seen[$at]=$true
    }
    $ends=@($seen.Keys | Sort-Object)+@($Bytes.Length)
    if ($ends[0] -ne $first) {throw 'Missing first frame.'}
    for ($k=1; $k -lt $ends.Count; $k++) {
        $last=$ends[$k]-1
        while($last -gt $ends[$k-1] -and $Bytes[$last] -eq 0) {$last--}
        if($Bytes[$last] -ne 217 -or $Bytes[($last-1)] -ne 255) {throw 'Incomplete SAVI frame.'}
    }
    return $true
}
