# Keep native objects and UUIDs out of the report. Never match two APIs by list order.
function Get-LcdIdentity($Card,[object[]]$Boards) {
    $ids=$Card.PCIIdentifiers
    $device='0x{0:X8}' -f $ids.DeviceID
    $sub='0x{0:X8}' -f $ids.subSystemId
    $colorful=Test-ColorfulBoard $device $sub
    $key=$null
    $pci=$null
    try {
        $bus=$Card.BusId
        $slot=$Card.BusSlotId
        if ($null -ne $bus -and $null -ne $slot) {
            $address=':{0:X2}:{1:X2}.0' -f $bus,$slot
            $rows=@($Boards | Where-Object {
                $_.PciBusId -in ("0000$address","00000000$address") -and
                $_.Device -eq $device -and $_.Subsystem -eq $sub
            })
            if ($rows.Count -eq 1 -and $rows[0].Key -match '\A[A-F0-9]{12}\z') {
                $key=$rows[0].Key
                $pci=$rows[0].PciBusId
            }
        }
    } catch { $key=$null }
    $product=$null
    $series=$null
    $igame=$false
    if ($colorful) {
        try {
            $info=$Card.CardInfo
            if ($null -ne $info -and $info.subSystemId -eq $ids.subSystemId) {
                $product=([string]$info.displayName).Trim()
                $series=([string]$info.cardMainType) -replace '^CMT_',''
                $igame=([string]$info.cardBrandType -eq 'CBT_iGame' -and $product -match '^iGame\b')
            }
        } catch {Write-Verbose 'Board product name unavailable.'}
    }
    [pscustomobject]@{
        Key=$key; Model=$Card.Name; Product=$product; Series=$series; Device=$device; Subsystem=$sub
        IsColorful=$colorful; IsIGame=$igame; PciBusId=$pci
    }
}

function Select-LcdTarget([object[]]$Identities,[string]$Key) {
    $candidates=@($Identities | Where-Object {$_.IsColorful})
    if ($Key) {$candidates=@($candidates | Where-Object {$_.Key -eq $Key})}
    if ($candidates.Count -ne 1) {throw 'Select exactly one Colorful GPU. Run Get-iGameLcd.ps1 and pass its unique -Key.'}
    return $candidates[0]
}

function Get-LcdProfile($Gpu,$State,[string]$Probe='OK') {
    $controller=$null
    $level='ReadOnly'
    $actions=@()
    $layouts=@()
    $mode=$null
    $flash=$null
    $names="$($Gpu.Model) $($Gpu.Product)"
    $vulcan=$Gpu.IsIGame -and ($Gpu.Series -eq 'Vulcan' -or $Gpu.Product -match '\bVulcan\b')
    $gen30=$names -match '\bRTX\s*30\d{2}(?!\d)'
    $gen40or50=$names -match '\bRTX\s*[45]0\d{2}(?!\d)'
    $why='No controller reply. A detachable display may use a separate connection.'
    if (!$Gpu.IsColorful) {
        $Probe='Skipped'
        $why='Not identified as a Colorful NVIDIA board.'
    } elseif ($Probe -ne 'OK' -or $null -eq $State) {
        if ($Probe -eq 'OK') {$Probe='NoReply'}
    } elseif ($null -eq $State.version -or $null -eq $State.currentDisplayMode -or $null -eq $State.flashStatus) {
        $Probe='Incomplete'
        $why='Incomplete LCD response.'
    } else {
        $controller=[string]$State.version
        $mode=[int]$State.currentDisplayMode
        $flash=[int]$State.flashStatus
        $why='No writer for this controller.'
        if ($controller -eq 'LCD3') {$layouts=@('480x128','240x128')}
        if ($controller -eq 'None') {$why='No onboard LCD reported.'}
        if ($controller -in 'LCD1','LCD2') {
            $known=$Gpu.Device -eq '0x1F0610DE' -and $Gpu.Subsystem -eq '0x120B7377' -and
                $Gpu.Model -match '\bRTX 2060 SUPER$'
            $differentGeneration=$gen30 -or $gen40or50
            if ($controller -eq 'LCD2' -and !$differentGeneration) {$layouts=@('480x80')}
            if ($differentGeneration) {
                $why='Controller inconsistent with this GPU generation. Check the display connection.'
            } elseif ($known -and $controller -eq 'LCD2') {
                $level='Tested'
                $why='Image and animation seen on this board profile. Other modes unverified.'
            } elseif ($known) {
                $why='Controller contradicts the tested board profile.'
            } elseif ($Gpu.IsIGame -and $Gpu.Key) {
                $level='Experimental'
                $why='Matching iGame interface only. This board has not been tested.'
            } else {
                $why='Unconfirmed iGame product or PCI location.'
            }
            if ($level -ne 'ReadOnly') {
                $actions=@('Temp','CoreFre','FanSpeed')
                if ($controller -eq 'LCD2') {$actions+=@('MemUsage','GPULoad','UserImage','Upload')}
            }
        }
    }
    # Suggested preview sizes do not prove that a screen is present or linked.
    if (!$layouts.Count -and $vulcan -and $gen30 -and (!$controller -or $controller -eq 'None')) {
        $layouts=@('480x128')
    }
    if (!$layouts.Count -and $vulcan -and $gen40or50 -and (!$controller -or $controller -in 'None','LCD4','LCD5A','LCD5B')) {
        $layouts=@('800x216')
    }
    [pscustomobject]@{
        Key=$Gpu.Key; Model=$Gpu.Model; Product=$Gpu.Product; Series=$Gpu.Series
        Device=$Gpu.Device; Subsystem=$Gpu.Subsystem; IsColorful=$Gpu.IsColorful; PciBusId=$Gpu.PciBusId
        Controller=$controller; Probe=$Probe; BeforeMode=$mode; Flash=$flash
        Support=$level; Reason=$why; Actions=$actions; PreviewSizes=$layouts
        RequiresOptIn=($level -eq 'Experimental'); Applied=$false
    }
}

function Assert-LcdAction($Profile,[string]$Action,[bool]$Apply,[bool]$Experimental,[string]$Key) {
    if ($Action -eq 'Status') {
        if ($Apply -or $Experimental) {throw 'Detection and status are read-only.'}
        return
    }
    if ($Profile.Support -notin 'Tested','Experimental' -or $Action -notin $Profile.Actions) {
        throw "Unsupported action for this screen. $($Profile.Reason)"
    }
    if ($Profile.Probe -ne 'OK' -or $null -eq $Profile.Flash -or $Profile.Flash -ne 0) {throw 'Screen is busy or unavailable.'}
    if ($Apply -and $Profile.Support -eq 'Experimental' -and
        (!$Experimental -or !$Key -or $Profile.Key -ne $Key)) {
        throw 'Untested board. Applying requires explicit -Experimental and the matching -Key.'
    }
}

function Get-LcdModeName([string]$Controller,[string]$Action) {
    if ($Controller -eq 'LCD1') {
        switch ($Action) {
            'Temp' {return 'Temperature'}
            'CoreFre' {return 'GPUClock'}
            'FanSpeed' {return 'FanSpeed'}
            default {throw 'Unsupported LCD1 mode.'}
        }
    }
    if ($Controller -ne 'LCD2') {throw 'Unsupported controller.'}
    return $Action
}
