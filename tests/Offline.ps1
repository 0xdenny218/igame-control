#Requires -Version 5.1
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Drawing
. "$root\scripts\Media.ps1"
. "$root\scripts\Runtime.ps1"
. "$root\scripts\Gpu.ps1"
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
"Passed $script:count offline checks."
