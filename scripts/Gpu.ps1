function Get-SmiPath {
    $exe=Join-Path ([Environment]::SystemDirectory) 'nvidia-smi.exe'
    if (!(Test-Path -LiteralPath $exe -PathType Leaf)) {throw 'NVIDIA System32 nvidia-smi.exe unavailable. Check the display driver.'}
    $sig=Get-AuthenticodeSignature -LiteralPath $exe
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=(NVIDIA Corporation|Microsoft Corporation),') {
        throw 'Unverified NVIDIA utility.'
    }
    return $exe
}

function Convert-GpuNumber([string]$Raw) {
    $num=0.0
    if ([double]::TryParse($Raw.Trim(),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$num) -and
        ![double]::IsNaN($num) -and ![double]::IsInfinity($num)) {return $num}
    return $null
}

function Get-DeviceKey([string]$Uuid) {
    $provider=[Security.Cryptography.SHA256]::Create()
    try {
        return [BitConverter]::ToString($provider.ComputeHash([Text.Encoding]::ASCII.GetBytes($Uuid))).Replace('-','').Substring(0,12)
    } finally {$provider.Dispose()}
}

function Test-ColorfulBoard([string]$Device,[string]$Subsystem) {
    return ($Device -match '\A0x[0-9A-F]{4}10DE\z' -and $Subsystem -match '\A0x[0-9A-F]{4}7377\z')
}

function Read-NvidiaBoard([string]$Exe) {
    $names='uuid,name,driver_version,pci.device_id,pci.sub_device_id,temperature.gpu,utilization.gpu,memory.used,memory.total,fan.speed,power.draw,power.limit,power.min_limit,power.max_limit,power.default_limit,clocks.current.graphics,clocks.current.memory,pci.bus_id'
    $rows=& $Exe "--query-gpu=$names" '--format=csv,noheader,nounits'
    if ($LASTEXITCODE -ne 0 -or !$rows) {throw 'NVIDIA query failed. No setting was requested.'}
    foreach ($row in $rows) {
        $v=$row -split ',\s*'
        if ($v.Length -ne 18 -or $v[0] -notmatch '^GPU-[0-9a-fA-F-]{36}$') {throw 'Unexpected NVIDIA result.'}
        [pscustomobject]@{
            Key=Get-DeviceKey $v[0]; Model=$v[1]; Driver=$v[2]; Device=$v[3]; Subsystem=$v[4]
            PciBusId=$v[17]; IsColorful=Test-ColorfulBoard $v[3] $v[4]
            TemperatureC=Convert-GpuNumber $v[5]; LoadPct=Convert-GpuNumber $v[6]
            MemoryUsedMiB=Convert-GpuNumber $v[7]; MemoryTotalMiB=Convert-GpuNumber $v[8]
            FanPct=Convert-GpuNumber $v[9]; DrawW=Convert-GpuNumber $v[10]
            LimitW=Convert-GpuNumber $v[11]; MinW=Convert-GpuNumber $v[12]
            MaxW=Convert-GpuNumber $v[13]; DefaultW=Convert-GpuNumber $v[14]
            CoreMHz=Convert-GpuNumber $v[15]; MemoryMHz=Convert-GpuNumber $v[16]
            Uuid=$v[0]
        }
    }
}

function Select-Board([object[]]$Boards,[string]$Key) {
    $found=@($Boards | Where-Object {$_.Key -eq $Key})
    if ($found.Count -ne 1) {throw 'Select exactly one GPU key reported by Get-iGameGpu.ps1.'}
    return $found[0]
}

function Get-PowerPlan($Board,[double]$Target,[bool]$Restore) {
    if(!(Test-ColorfulBoard $Board.Device $Board.Subsystem)) {
        throw 'Power controls require an identified Colorful NVIDIA board.'
    }
    foreach ($x in @($Board.MinW,$Board.LimitW,$Board.DefaultW,$Board.MaxW,$Target)) {
        if ($null -eq $x -or [double]::IsNaN($x) -or [double]::IsInfinity($x) -or $x -le 0) { throw 'Missing or invalid power reading.' }
    }
    if ($Board.MinW -gt $Board.DefaultW -or $Board.DefaultW -gt $Board.MaxW -or
        $Board.LimitW -lt $Board.MinW -or $Board.LimitW -gt $Board.DefaultW -or
        $Target -lt $Board.MinW -or $Target -gt $Board.DefaultW) {throw 'Unsupported state or target outside the allowed minimum-to-default range.'}
    if (!$Restore -and $Target -ge $Board.LimitW) {throw 'A new cap must lower the current limit. Use Restore for a prior value.'}
    [pscustomobject]@{Version=1; Key=$Board.Key; Device=$Board.Device; Subsystem=$Board.Subsystem; BeforeW=$Board.LimitW; TargetW=$Target; DefaultW=$Board.DefaultW}
}
