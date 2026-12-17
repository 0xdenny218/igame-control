#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Status','Upload','UserImage','Temp','CoreFre','GPULoad','FanSpeed','MemUsage')]
    [string]$Action='Status',
    [string]$Media,
    [ValidatePattern('^[0-9a-fA-F]{64}$')][string]$Sha256,
    [switch]$Apply,
    [ValidatePattern('\A[A-Fa-f0-9]{12}\z')][string]$Key,
    [switch]$Experimental,
    [string]$Runtime="$env:LOCALAPPDATA\igame-control\2.0.0.85"
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Runtime.ps1"
. "$PSScriptRoot\Media.ps1"
. "$PSScriptRoot\Transfer.ps1"
. "$PSScriptRoot\Gpu.ps1"
. "$PSScriptRoot\LcdProfiles.ps1"
. "$PSScriptRoot\LcdReader.ps1"
if ($PSVersionTable.PSEdition -ne 'Desktop' -or ![Environment]::Is64BitProcess) { throw 'Use a fresh 64-bit Windows PowerShell 5.1 process.' }
if ($Action -eq 'Status') {Assert-LcdAction $null $Action $Apply $Experimental $Key}
if ($Action -ne 'Upload' -and ($Media -or $Sha256)) {throw 'Media arguments need -Action Upload.'}
$base=(Get-LocalPath $Runtime).TrimEnd('\')
Assert-Runtime $base
if (Get-Process -Name 'iGameCenter','iGameCenter.Service' -ErrorAction SilentlyContinue) {throw 'Close the other LCD controller before accessing this screen.'}
$mutex=New-Object Threading.Mutex($false,'Local\iGameControl-LCD2')
$locked=$false
$opened=$false
$oldPath=$env:PATH
$oldCwd=[Environment]::CurrentDirectory
$job=$null
$panel=$null

try {
    $locked=$mutex.WaitOne(0)
    if (!$locked) {throw 'A panel operation is in progress.'}
    if ($Action -eq 'Upload') {
        if (!$Media -or !$Sha256) {throw 'Provide -Media and -Sha256 from New-iGameMedia.ps1.'}
        $file=Get-Item -LiteralPath (Get-LocalPath $Media)
        if ($file.Length -gt 2000000) {throw 'Media exceeds 2 MB.'}
        Assert-Digest $file.FullName $Sha256
        $bytes=[IO.File]::ReadAllBytes($file.FullName)
        $animated=Test-LcdPayload $bytes
        $ext=if($animated){'.savi'}else{'.bmp'}
        if ($file.Extension -ne $ext) {throw 'Wrong extension.'}
        $job=New-PrivateWorkDirectory
        $staged=Join-Path $job ('picture'+$ext)
        if ($staged -match '[^\x20-\x7e]' -or $staged.Length -gt 235) {throw 'Set TEMP for this process to a short, private, ASCII-only local directory.'}
        [IO.File]::WriteAllBytes($staged,$bytes)
        Assert-Digest $staged $Sha256
    }
    $boards=@(Open-LcdReader $base $Key)
    $opened=$true
    $cards=@([iGameAPI.NVAPI.CSharp.NvCard]::EnumNvCard())
    $identities=@(Get-LcdCatalog $cards $boards)
    $selected=Select-LcdTarget $identities $Key
    $gpu=$cards[$selected.Index]
    $before=Read-CardProfile $selected $cards
    Assert-LcdAction $before $Action $Apply $Experimental $Key
    $report=[ordered]@{Action=$Action}
    foreach ($prop in $before.PSObject.Properties) {$report[$prop.Name]=$prop.Value}
    if ($Action -eq 'Upload') {
        $report['Animated']=$animated
        $report['Bytes']=$bytes.Length
        $report['SHA256']=$Sha256
    }
    # Only open the writable interface for a validated, explicit request.
    if ($Apply) {
        $panel=[iGameAPI.LCD.CSharp.LCD]::GetGCardLCD($gpu.GPUHandle,$null)
        if ($null -eq $panel -or $panel.GPUHandle -ne $gpu.GPUHandle -or
            [string]$panel.Version -ne $before.Controller -or
            ($before.Controller -eq 'LCD1' -and $panel -isnot [iGameAPI.LCD.CSharp.ILCD1]) -or
            ($before.Controller -eq 'LCD2' -and $panel -isnot [iGameAPI.LCD.CSharp.ILCD2])) {
            throw 'LCD interface or target mismatch.'
        }
        $live=Read-CardProfile $selected $cards
        if ($live.Controller -ne $before.Controller) {throw 'Controller changed since preflight.'}
        Assert-LcdAction $live $Action $Apply $Experimental $Key
        $display=if ($Action -eq 'Upload') {'UserImage'} else {$Action}
        $modeName=Get-LcdModeName $before.Controller $display
        $enumType=if ($before.Controller -eq 'LCD1') {[iGameAPI.Contracts.LCD.LCD1DisplayMode]} else {[iGameAPI.Contracts.LCD.LCD2DisplayMode]}
        $mode=[Enum]::Parse($enumType,$modeName,$true)
        $panel.AutoSwitching=$false
        if ($Action -eq 'Upload') {
            Send-LcdPayload $panel $staged $animated $report
            $Action='UserImage'
        }
        $panel.CurrentDisplayMode=$mode
        Start-Sleep -Milliseconds 1500
        $after=Read-PanelState $gpu.GPUHandle
        if ($null -eq $after) {throw 'No reply after request. Inspect the panel. Do not retry automatically.'}
        $report['AfterMode']=[int]$after.currentDisplayMode
        $report['AfterFlash']=[int]$after.flashStatus
        if ([string]$after.version -ne $before.Controller -or $after.flashStatus -ne 0 -or
            ($Action -eq 'UserImage' -and $after.currentDisplayMode -ne 7)) {
            throw "Mode unconfirmed (mode $($after.currentDisplayMode), status $($after.flashStatus)). Do not retry automatically."
        }
        $report['Applied']=$true
        $report['ModeRequested']=$mode.ToString()
        $report['UserImageConfirmed']=($Action -eq 'UserImage' -and $after.currentDisplayMode -eq 7)
    }
    $report | ConvertTo-Json
} finally {
    if ($null -ne $panel) {$panel.Close()}
    if ($opened) {[iGameAPI.NVAPI.CSharp.NvCard]::UnloadNVAPI()}
    [Environment]::CurrentDirectory=$oldCwd
    $env:PATH=$oldPath
    if ($locked) {$mutex.ReleaseMutex()}
    $mutex.Dispose()
    if ($job) { Clear-PrivateWorkDirectory $job }
}
