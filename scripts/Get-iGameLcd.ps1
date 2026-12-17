#Requires -Version 5.1
# Read-only inventory. Does not construct a writable panel, open COM ports or load the transfer code.
[CmdletBinding()]
param(
    [ValidatePattern('\A[A-Fa-f0-9]{12}\z')][string]$Key,
    [string]$Runtime="$env:LOCALAPPDATA\igame-control\2.0.0.85"
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Runtime.ps1"
. "$PSScriptRoot\Gpu.ps1"
. "$PSScriptRoot\LcdProfiles.ps1"
. "$PSScriptRoot\LcdReader.ps1"
if ($PSVersionTable.PSEdition -ne 'Desktop' -or ![Environment]::Is64BitProcess) {throw 'Use a fresh 64-bit Windows PowerShell 5.1 process.'}
$base=(Get-LocalPath $Runtime).TrimEnd('\')
Assert-Runtime $base
if (Get-Process -Name 'iGameCenter','iGameCenter.Service' -ErrorAction SilentlyContinue) {throw 'Close the other LCD controller first.'}
$mutex=New-Object Threading.Mutex($false,'Local\iGameControl-LCD2')
$locked=$false
$opened=$false
$oldPath=$env:PATH
$oldCwd=[Environment]::CurrentDirectory
try {
    $locked=$mutex.WaitOne(0)
    if (!$locked) {throw 'A panel operation is in progress.'}
    $boards=@(Open-LcdReader $base $Key)
    $opened=$true
    $cards=@([iGameAPI.NVAPI.CSharp.NvCard]::EnumNvCard())
    $identities=@(Get-LcdCatalog $cards $boards)
    if ($Key) {$identities=@(Select-LcdTarget $identities $Key)}
    $profiles=@(foreach ($id in $identities) {Read-CardProfile $id $cards})
    [pscustomobject]@{Action='Detect'; Applied=$false; GPUs=$profiles} | ConvertTo-Json -Depth 5
} finally {
    if ($opened) {[iGameAPI.NVAPI.CSharp.NvCard]::UnloadNVAPI()}
    [Environment]::CurrentDirectory=$oldCwd
    $env:PATH=$oldPath
    if ($locked) {$mutex.ReleaseMutex()}
    $mutex.Dispose()
}
