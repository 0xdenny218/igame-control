#Requires -Version 5.1
[CmdletBinding(DefaultParameterSetName='Lower')]
param(
    [Parameter(Mandatory)][ValidatePattern('^[A-Fa-f0-9]{12}$')][string]$Key,
    [Parameter(Mandatory,ParameterSetName='Lower')][ValidateRange(1,2000)][int]$Watts,
    [Parameter(Mandatory,ParameterSetName='Restore')][switch]$Restore,
    [Parameter(Mandatory)][string]$StateFile,
    [switch]$Apply
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Runtime.ps1"
. "$PSScriptRoot\Gpu.ps1"
$state=Get-LocalPath $StateFile
if([IO.Path]::GetExtension($state) -ne '.json') {throw 'Use a local JSON journal.'}
$exe=Get-SmiPath
$mutex=New-Object Threading.Mutex($false,('Local\iGamePower-'+$Key.ToUpperInvariant()))
$locked=$false
try {
    $locked=$mutex.WaitOne(0)
    if(!$locked) {throw 'Another adjustment is in progress.'}
    $gpu=Select-Board @(Read-NvidiaBoard $exe) $Key
    if ($Restore) {
        $prior=Get-Content -Raw -LiteralPath $state | ConvertFrom-Json
        if ($prior.Version -ne 1 -or $prior.Key -ne $gpu.Key -or $prior.Device -ne $gpu.Device -or
            $prior.Subsystem -ne $gpu.Subsystem -or $prior.DefaultW -ne $gpu.DefaultW -or
            $prior.TargetW -ne $gpu.LimitW -or $prior.BeforeW -le $prior.TargetW) {
            throw 'Stale journal or changed device. Recheck current settings.'
        }
        $target=[double]$prior.BeforeW
    } else {
        if(Test-Path -LiteralPath $state) {throw 'Choose a new journal. Existing backups are preserved.'}
        $target=[double]$Watts
    }
    $plan=Get-PowerPlan $gpu $target ([bool]$Restore)
    if (!$Apply) { [pscustomobject]@{Applied=$false; Restore=[bool]$Restore; Plan=$plan} | ConvertTo-Json; return }
    $admin=New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if(!$admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'NVIDIA power changes require administrator permission.' }
    if (!$Restore) {
        $stream=[IO.File]::Open($state,'CreateNew','Write','None')
        try {
            $bytes=[Text.Encoding]::UTF8.GetBytes(($plan | ConvertTo-Json))
            $stream.Write($bytes,0,$bytes.Length)
            $stream.Flush($true)
        } finally {$stream.Dispose()}
    }
    $live=Select-Board @(Read-NvidiaBoard $exe) $Key
    if ($live.Uuid -ne $gpu.Uuid -or $live.LimitW -ne $plan.BeforeW -or $live.DefaultW -ne $plan.DefaultW) { throw 'GPU changed since preflight. No write attempted.' }
    $null=Get-PowerPlan $live $target ([bool]$Restore)
    $w=$target.ToString('0.###',[Globalization.CultureInfo]::InvariantCulture)
    $null=& $exe '-i' $live.Uuid '-pl' $w
    if ($LASTEXITCODE -ne 0) { throw 'NVIDIA rejected the request. Inspect current power and permissions. Do not retry or use alternative hardware writes.' }
    Start-Sleep -Milliseconds 800
    $check=Select-Board @(Read-NvidiaBoard $exe) $Key
    if ($null -eq $check.LimitW -or [math]::Abs($check.LimitW-$target) -gt 0.01) {
        throw "Power readback mismatch. Requested $w W, observed $($check.LimitW) W. Inspect the journal before any further changes."
    }
    [pscustomobject]@{Applied=$true; Restore=[bool]$Restore; Plan=$plan; VerifiedW=$check.LimitW} | ConvertTo-Json
} finally {
    if ($locked) {$mutex.ReleaseMutex()}
    $mutex.Dispose()
}
