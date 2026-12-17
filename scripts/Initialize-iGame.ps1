#Requires -Version 5.1
[CmdletBinding(DefaultParameterSetName='Local')]
param(
    [Parameter(ParameterSetName='Local',Mandatory)][string]$Installer,
    [Parameter(ParameterSetName='Local',Mandatory)][string]$UnpackerZip,
    [Parameter(ParameterSetName='Online',Mandatory)][switch]$Download,
    [string]$Runtime = "$env:LOCALAPPDATA\igame-control\2.0.0.85"
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Runtime.ps1"
$Runtime=(Get-LocalPath $Runtime).TrimEnd('\')
if (Test-Path -LiteralPath $Runtime) {
    Assert-Runtime $Runtime
    "Verified existing runtime at $Runtime"
    return
}
$work=New-PrivateWorkDirectory
try {
    $pkg="$work\colorful.exe"
    $zip="$work\extractor.zip"
    if ($PSCmdlet.ParameterSetName -eq 'Online') {
        if (!$Download) { throw 'Pass -Download or provide both local files.' }
        $ProgressPreference='SilentlyContinue'
        $page='https://www.colorful.cn/igamecenter/'
        $url='https://download.colorful.cn/iGameCenter/iGameCenter-2.0.0.85-2026.12.04-Installer_Prod.exe'
        $null=Invoke-WebRequest -UseBasicParsing -Uri $page -SessionVariable site -TimeoutSec 30
        Invoke-WebRequest -UseBasicParsing -Uri $url -Headers @{Referer=$page} -WebSession $site -OutFile $pkg -TimeoutSec 300
        Invoke-WebRequest -UseBasicParsing -Uri 'https://www.rathlev-home.de/tools/download/innounp-2.zip' -OutFile $zip -TimeoutSec 60
    } else {
        [IO.File]::Copy((Get-LocalPath $Installer),$pkg)
        [IO.File]::Copy((Get-LocalPath $UnpackerZip),$zip)
    }
    Assert-Digest $pkg '095A87A304BF606484007A6FD102BFFE593AAD9152CE3ABF119C386066E73601'
    Assert-Publisher $pkg
    Assert-Digest $zip 'D987918FA192BD05C775492BE3F49B73CBA526D74102C6BF7D81839C6CA445FA'
    Expand-Archive -LiteralPath $zip -DestinationPath "$work\extractor"
    $tool="$work\extractor\innounp.exe"
    Assert-Digest $tool '7A648C331807B539AF90F84862EEC33BAB01E149B6137A6DEB1819E27A3D58C3'
    Assert-Digest "$work\extractor\isunzstd.dll" '779BC2C6442D1E3640322A34B8D6F0DA3DB11687FFB71562DD0EE6790742BA3F'
    $files=@((Get-ComponentMap).Keys | ForEach-Object { '{app}\' + $_ })
    Push-Location -LiteralPath $work
    try {
        & $tool -x -y '-dcomponents' $pkg @files | Out-Null
        if ($LASTEXITCODE -ne 0) {throw "Unpacking failed ($LASTEXITCODE)."}
    } finally {Pop-Location}
    $stage="$work\components\{app}"
    Assert-Runtime $stage
    $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Runtime))
    if(Test-Path -LiteralPath $Runtime){throw 'Destination changed during setup.'}
    Copy-Item -LiteralPath $stage -Destination $Runtime -Recurse
    Assert-Runtime $Runtime
    "Verified runtime at $Runtime"
} finally { Clear-PrivateWorkDirectory $work }
