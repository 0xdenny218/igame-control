#Requires -Version 5.1
[CmdletBinding()]
param([ValidateRange(1,120)][int]$Samples=1,[ValidateRange(1,60)][int]$Interval=2)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Gpu.ps1"
$exe=Get-SmiPath
for ($i=0; $i -lt $Samples; $i++) {
    if ($i -gt 0) {Start-Sleep -Seconds $Interval}
    $boards=@(Read-NvidiaBoard $exe | Select-Object -Property * -ExcludeProperty Uuid)
    [pscustomobject]@{Time=(Get-Date).ToString('o'); GPUs=$boards} | ConvertTo-Json -Depth 4 -Compress
}
