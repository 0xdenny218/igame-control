#Requires -Version 5.1
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Drawing
. "$root\scripts\Media.ps1"
. "$root\scripts\Runtime.ps1"
. "$root\scripts\Gpu.ps1"
. "$root\scripts\LcdProfiles.ps1"
. "$root\scripts\LcdReader.ps1"
$script:count=0
function Expect([bool]$pass,[string]$label) {
    if (!$pass) {throw "Failed: $label"}
    $script:count++
}
function Expect-Rejection([scriptblock]$Operation,[string]$Message) {
    $rejected=$false
    try { $null=& $Operation } catch { $rejected=($_.Exception.Message -like "*$Message*") }
    Expect $rejected $Message
}
foreach($file in Get-ChildItem -LiteralPath "$root\scripts" -File -Filter '*.ps1') {
    $errors=$null; $tokens=$null
    $null=[Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
    Expect ($errors.Count -eq 0) $file.Name
}
Expect ((Get-ComponentMap).Count -eq 19) 'Runtime manifest'
$work=New-PrivateWorkDirectory
try {
    $bmp=[Drawing.Bitmap]::new(480,80)
    $bmp.SetPixel(0,0,[Drawing.Color]::Red)
    $bmp.SetPixel(1,0,[Drawing.Color]::Lime)
    $bmp.SetPixel(2,0,[Drawing.Color]::Blue)
    $bmp.Save("$work\art.png",[Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    foreach ($layout in '480x80','480x128','240x128','800x216') {
        $view=& "$root\scripts\New-iGameMedia.ps1" -Source "$work\art.png" -Destination "$work\$layout.png" -Canvas $layout | ConvertFrom-Json
        $img=[Drawing.Bitmap]::FromFile($view.Path)
        try {
            Expect (("$($img.Width)x$($img.Height)" -eq $layout) -and $view.PreviewOnly -and !$view.Uploadable) "Canvas $layout"
        } finally { $img.Dispose() }
    }
    Expect-Rejection { & "$root\scripts\New-iGameMedia.ps1" -Source "$work\art.png" -Destination "$work\bad.bmp" -Canvas '480x128' } 'PNG destination'
    Expect-Rejection { Test-LcdPayload ([IO.File]::ReadAllBytes("$work\800x216.png")) } 'Unknown payload'
    $report=& "$root\scripts\New-iGameMedia.ps1" -Source "$work\art.png" -Destination "$work\panel.bmp" -Preview "$work\check.png" | ConvertFrom-Json
    $preview=[Drawing.Bitmap]::FromFile($report.Preview)
    try {
        Expect ($preview.Width -eq 480 -and $preview.Height -eq 80 -and $preview.GetPixel(0,0).R -gt 240) 'Preview'
    } finally { $preview.Dispose() }
    $raw=[IO.File]::ReadAllBytes($report.Path)
    Expect ($raw.Length -eq 76866) 'LCD bitmap length'
    Expect (!(Test-LcdPayload $raw)) 'Static image'
    Expect ([BitConverter]::ToString($raw,66,6) -eq '00-F8-E0-07-1F-00') 'First row RGB565'
    Expect-Rejection { & "$root\scripts\New-iGameMedia.ps1" -Source "$work\art.png" -Destination "$work\panel.bmp" } 'new output'
    $raw[22]=0
    Expect-Rejection { Test-LcdPayload $raw } 'RGB565'
    Expect-Rejection { Test-LcdPayload ([byte[]]::new(2000001)) } 'length'
    $clip=[byte[]]::new(760)
    [Text.Encoding]::ASCII.GetBytes('SAVI').CopyTo($clip,0)
    Expect-Rejection { Test-LcdPayload $clip } 'header'
    Expect-Rejection { Assert-Digest "$work\panel.bmp" ('0'*64) } 'mismatched'
} finally { Clear-PrivateWorkDirectory $work }

$board=[pscustomobject]@{Key='AA00112233FF';Device='0x1F0610DE';Subsystem='0x120B7377';MinW=100;LimitW=180;DefaultW=180;MaxW=220}
$plan=Get-PowerPlan $board 160 $false
Expect ($plan.BeforeW -eq 180 -and $plan.TargetW -eq 160) 'Power plan'
Expect-Rejection {Get-PowerPlan $board 90 $false} 'outside'
Expect-Rejection {Get-PowerPlan $board 200 $true} 'outside'
Expect-Rejection {Select-Board @($board,$board) $board.Key} 'exactly one'
Expect-Rejection {Select-Board @($board) '000000000000'} 'exactly one'
Expect ($null -eq (Convert-GpuNumber '[N/A]')) 'Not supported'
$board.LimitW=160
Expect-Rejection {Get-PowerPlan $board 170 $false} 'must lower'
Expect ((Get-PowerPlan $board $plan.BeforeW $true).TargetW -eq 180) 'Restore'
$board.MinW=$null
Expect-Rejection { Get-PowerPlan $board 150 $false } 'Missing'
$board.Subsystem='0x00000000'
Expect-Rejection { Get-PowerPlan $board 150 $false } 'Colorful'
. "$root\scripts\Transfer.ps1"
# Pure in-memory stand-in. No DLL loading and no graphics device.
$fake=[pscustomobject]@{UploadPercent=100; UploadResult=0; Calls=0; IsMovie=$false}
$fake | Add-Member -MemberType ScriptMethod -Name UploadImage -Value {
    param($path,$isAnimation)
    $this.IsMovie=$isAnimation
    $this.Calls++
}
$log=@{}
& {
    function Start-Sleep([int]$Milliseconds) {}
    Send-LcdPayload $fake 'synthetic.savi' $true $log
    Expect ($fake.IsMovie -and $log.UploadPercent -eq 100 -and $log.UploadResult -eq 0) 'Completed animation'
    $fake.UploadPercent=82
    Expect-Rejection { Send-LcdPayload $fake 'synthetic.bmp' $false @{} } 'Transfer not confirmed'
    Expect (!$fake.IsMovie) 'Bitmap flag'
    $fake.UploadResult=3
    $fake.UploadPercent=100
    Expect-Rejection { Send-LcdPayload $fake 'synthetic.savi' $true @{} } 'Transfer not confirmed'
    Expect ($fake.Calls -eq 3) 'No duplicate transfers'
}
# Fabricated board and controller replies test routing, not physical compatibility.
function New-TestCard([int]$Bus,[uint32]$Device,[uint32]$Sub,[string]$Model) {
    [pscustomobject]@{
        Name=$Model; BusId=$Bus; BusSlotId=0; GPUHandle=$Bus
        PCIIdentifiers=[pscustomobject]@{DeviceID=$Device;subSystemId=$Sub}
        CardInfo=[pscustomobject]@{displayName="iGame $Model Vulcan";cardBrandType='CBT_iGame';cardMainType='CMT_Vulcan';subSystemId=$Sub}
    }
}
function New-TestReply([string]$version,[int]$busy=0) {
    [pscustomobject]@{version=$version;currentDisplayMode=7;flashStatus=$busy}
}
$a=New-TestCard 8 0x1F0610DE 0x120B7377 'GeForce RTX 2060 SUPER'
$b=New-TestCard 11 0x111110DE 0x22227377 'GeForce RTX 2070 SUPER'
$c=New-TestCard 12 0x111110DE 0x22227377 'GeForce RTX 2070 SUPER'
$other=New-TestCard 13 0x111110DE 0x22221043 'GeForce RTX 2070 SUPER'
$keyB='BBBBBBBBBBBB';$keyC='CCCCCCCCCCCC'
$smiB=[pscustomobject]@{Device='0x111110DE';Subsystem='0x22227377';Key=$keyB;PciBusId='00000000:0B:00.0'}
$smiC=[pscustomobject]@{Device='0x111110DE';Subsystem='0x22227377';Key=$keyC;PciBusId='0000:0c:00.0'}
$cards=@($other,$a,$b,$c)
$ids=@(Get-LcdCatalog $cards @($smiC,$smiB))
Expect ($ids.Count -eq 4 -and $ids[2].Key -eq $keyB -and $ids[3].Key -eq $keyC) 'Two identical cards in reverse telemetry order'
Expect ((Select-LcdTarget $ids $keyC).Index -eq 3) 'Unique PCI match'
Expect-Rejection {Select-LcdTarget $ids ''} 'exactly one'
Expect-Rejection {Select-LcdTarget $ids 'FFFFFFFFFFFF'} 'exactly one'
Expect-Rejection {Select-LcdTarget @($ids[2],$ids[2]) $keyB} 'exactly one'
Expect (!$ids[0].IsColorful -and (Read-CardProfile $ids[0] $cards).Probe -eq 'Skipped') 'Skip foreign PCI vendor'
Expect (!(Test-ColorfulBoard '0x11111002' '0x22227377')) 'Reject non-NVIDIA'
Expect (!(Get-LcdIdentity $b @($smiB,$smiB)).Key) 'Do not guess duplicate PCI rows'
$verified=Get-LcdProfile $ids[1] (New-TestReply 'LCD2')
Expect ($verified.Support -eq 'Tested' -and $verified.Actions -contains 'Upload' -and $verified.PreviewSizes[0] -eq '480x80') 'Original LCD2 profile'
Expect ((Get-LcdProfile $ids[1] (New-TestReply 'LCD1')).Support -eq 'ReadOnly') 'Unexpected controller for tested PCI pair'
Expect-Rejection {Assert-LcdAction $verified 'Status' $true $false ''} 'read-only'
$candidate=Get-LcdProfile $ids[2] (New-TestReply 'LCD2')
Expect ($candidate.Support -eq 'Experimental' -and $candidate.RequiresOptIn -and $candidate.Actions -contains 'Upload') 'Other LCD2'
Expect ($candidate.PciBusId -eq $smiB.PciBusId) 'Expose the matched PCI location'
Assert-LcdAction $candidate 'Upload' $false $false ''
Expect-Rejection {Assert-LcdAction $candidate 'Upload' $true $false $keyB} 'Experimental'
Expect-Rejection {Assert-LcdAction $candidate 'Upload' $true $true $keyC} 'matching'
Expect-Rejection {Assert-LcdAction $candidate 'Temp' $true $true ''} 'matching'
Assert-LcdAction $candidate 'Upload' $true $true $keyB
$first=Get-LcdProfile $ids[2] (New-TestReply 'LCD1')
Expect ($first.Support -eq 'Experimental' -and $first.Actions.Count -eq 3) 'LCD1 readings only'
Assert-LcdAction $first 'Temp' $true $true $keyB
Expect ((Get-LcdModeName 'LCD1' 'Temp') -eq 'Temperature' -and (Get-LcdModeName 'LCD1' 'CoreFre') -eq 'GPUClock') 'LCD1 enum mapping'
Expect-Rejection {Assert-LcdAction $first 'Upload' $true $true $keyB} 'Unsupported'
Expect-Rejection {Assert-LcdAction $first 'UserImage' $true $true $keyB} 'Unsupported'
Expect-Rejection {Assert-LcdAction (Get-LcdProfile $ids[2] (New-TestReply 'LCD2' 1)) 'Upload' $true $true $keyB} 'busy'
foreach ($version in 'None','LCD3','LCD4','LCD5A','LCD5B','LCDMboard1','LCDSigapes','99') {
    $p=Get-LcdProfile $ids[2] (New-TestReply $version)
    Expect ($p.Controller -eq $version -and $p.Support -eq 'ReadOnly' -and !$p.Actions.Count) "Read only $version"
    Expect-Rejection {Assert-LcdAction $p 'Upload' $true $true $keyB} 'Unsupported'
}
Expect ((Get-LcdProfile $ids[2] (New-TestReply 'LCD3')).PreviewSizes -join ',' -eq '480x128,240x128') 'LCD3 canvas choices'
Expect ((Get-LcdProfile $ids[2] $null).Probe -eq 'NoReply') 'Missing response'
Expect ((Get-LcdProfile $ids[2] ([pscustomobject]@{version='LCD2'})).Support -eq 'ReadOnly') 'Incomplete response'
Expect ((Get-LcdProfile (Get-LcdIdentity $b @()) (New-TestReply 'LCD2')).Support -eq 'ReadOnly') 'Unmatched key'
$b.CardInfo.subSystemId=0
Expect ((Get-LcdProfile (Get-LcdIdentity $b @($smiB)) (New-TestReply 'LCD2')).Support -eq 'ReadOnly') 'Inconsistent product identity'
foreach ($model in 'GeForce RTX 4090','GeForce RTX 5080','NVIDIA GeForce RTX 4090D','GeForce RTX5090D') {
    $detached=New-TestCard 11 0x111110DE 0x22227377 $model
    if ($model -like '*D') {$detached.CardInfo.cardMainType=$null}
    $p=Get-LcdProfile (Get-LcdIdentity $detached @($smiB)) $null
    Expect ($p.PreviewSizes[0] -eq '800x216' -and !$p.Controller -and !$p.Actions.Count) 'Detachable preview is not screen detection'
    $conflict=Get-LcdProfile (Get-LcdIdentity $detached @($smiB)) (New-TestReply 'LCD2')
    Expect ($conflict.Support -eq 'ReadOnly' -and !$conflict.Actions.Count) 'No LCD2 fallback on a modern Vulcan'
}
$detached.Name='GeForce'
$productOnly=Get-LcdProfile (Get-LcdIdentity $detached @($smiB)) (New-TestReply 'LCD2')
Expect ($productOnly.Support -eq 'ReadOnly' -and !$productOnly.Actions.Count) 'Modern product overrides missing core model'
$v30=New-TestCard 11 0x111110DE 0x22227377 'GeForce RTX 3090 Ti'
$unlinked=Get-LcdProfile (Get-LcdIdentity $v30 @($smiB)) $null
Expect ($unlinked.PreviewSizes[0] -eq '480x128' -and !$unlinked.Controller -and !$unlinked.Actions.Count) 'Vulcan 30 preview only'
& {
    function Read-PanelState([IntPtr]$Handle) {
        if ($Handle.ToInt64() -eq 11) {throw 'Mock failed query'}
        return New-TestReply 'LCD3'
    }
    Expect ((Read-CardProfile $ids[2] $cards).Probe -eq 'ProbeFailed') 'Isolate failed query'
    Expect ((Read-CardProfile $ids[3] $cards).Controller -eq 'LCD3') 'Next GPU still works'
}
"Passed $script:count offline checks."
