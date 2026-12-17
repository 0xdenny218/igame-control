#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Status','Upload','UserImage','Temp','CoreFre','GPULoad','FanSpeed','MemUsage')]
    [string]$Action='Status',
    [string]$Media,
    [ValidatePattern('^[0-9a-fA-F]{64}$')][string]$Sha256,
    [switch]$Apply,
    [string]$Runtime="$env:LOCALAPPDATA\igame-control\2.0.0.85"
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Runtime.ps1"
. "$PSScriptRoot\Media.ps1"
. "$PSScriptRoot\Transfer.ps1"
if ($PSVersionTable.PSEdition -ne 'Desktop' -or ![Environment]::Is64BitProcess) { throw 'Use a fresh 64-bit Windows PowerShell 5.1 process.' }
if ($Action -eq 'Status' -and $Apply) {throw 'Status is read-only.'}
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

function Read-PanelState([IntPtr]$Handle) {
    $data=New-Object iGameAPI.Contracts.LCD.LcdData
    $method=[iGameAPI.LCD.CSharp.LCD].Assembly.GetType('iGameAPI.LCD.CSharp.LCDInterface').GetMethod('GetLCDInfo')
    $state=[object[]]@($Handle,$data)
    if (!$method.Invoke($null,$state)) {throw 'No LCD reply. Stop without writing.'}
    return $state[1]
}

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
    $env:PATH="$base\iGameAPI;$env:SystemRoot\System32;$env:SystemRoot"
    [Environment]::CurrentDirectory=$base
    foreach ($name in 'iGameAPI.Contracts','iGameCenter.Contracts','iGameAPI.NVAPI.CSharp','iGameAPI.LCD.CSharp') {
        $dll=[Reflection.Assembly]::LoadFrom("$base\$name.dll")
        if ($dll.Location -ne "$base\$name.dll") {throw 'Unexpected assembly location.'}
    }
    $opened=[iGameAPI.NVAPI.CSharp.NvCard]::LoadNVAPI()
    if (!$opened) {throw 'NVIDIA API unavailable.'}
    $cards=@([iGameAPI.NVAPI.CSharp.NvCard]::EnumNvCard())
    $matchesFound=@($cards | Where-Object {
        $_.Name -match 'RTX 2060 SUPER' -and $_.PCIIdentifiers.DeviceID -eq 0x1F0610DE -and
        $_.PCIIdentifiers.subSystemId -eq 0x120B7377
    })
    if ($matchesFound.Count -ne 1) {throw 'Requires exactly one tested RTX 2060 SUPER (1F0610DE/120B7377). Other cards can use Get-iGameGpu.ps1.'}
    $gpu=$matchesFound[0]
    $before=Read-PanelState $gpu.GPUHandle
    if ($before.version -ne [iGameAPI.Contracts.LCD.LCD_IC_VERSION]::LCD2) {throw 'Expected an LCD2 controller.'}
    $panel=[iGameAPI.LCD.CSharp.LCD]::GetGCardLCD($gpu.GPUHandle,$null)
    if ($panel -isnot [iGameAPI.LCD.CSharp.ILCD2]) {throw 'LCD2 interface unavailable.'}
    $report=[ordered]@{Model=$gpu.Name; Controller='LCD2'; BeforeMode=[int]$before.currentDisplayMode; Flash=[int]$before.flashStatus; Action=$Action; Applied=$false}
    if ($Action -eq 'Upload') {
        $report['Animated']=$animated
        $report['Bytes']=$bytes.Length
        $report['SHA256']=$Sha256
    }
    if (!$Apply) { $report | ConvertTo-Json; return }
    if ($before.flashStatus -ne 0) {throw 'Screen is busy.'}
    $panel.AutoSwitching=$false
    if ($Action -eq 'Upload') {
        Send-LcdPayload $panel $staged $animated $report
        $Action='UserImage'
    }
    $mode=[Enum]::Parse([iGameAPI.Contracts.LCD.LCD2DisplayMode],$Action,$true)
    $panel.CurrentDisplayMode=$mode
    Start-Sleep -Milliseconds 1500
    $after=Read-PanelState $gpu.GPUHandle
    $report['AfterMode']=[int]$after.currentDisplayMode
    $report['AfterFlash']=[int]$after.flashStatus
    if ($after.version -ne $before.version -or $after.flashStatus -ne 0 -or
        ($Action -eq 'UserImage' -and $after.currentDisplayMode -ne 7)) {
        throw "Mode unconfirmed (mode $($after.currentDisplayMode), status $($after.flashStatus)). Do not retry automatically."
    }
    $report['Applied']=$true
    $report['ModeRequested']=$mode.ToString()
    $report['UserImageConfirmed']=($Action -eq 'UserImage' -and $after.currentDisplayMode -eq 7)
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
