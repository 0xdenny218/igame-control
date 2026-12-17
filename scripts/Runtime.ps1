# Shared helpers for Windows PowerShell 5.1. The runtime is private to this user.
function Get-LocalPath([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { throw 'A local path is required.' }
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if ($full -notmatch '^[A-Za-z]:\\' -or $full.Substring(2).Contains(':')) { throw 'Use a local file path.' }
    return $full
}

function Get-ComponentMap {
    $map = @{}
    foreach ($s in Get-Content -LiteralPath "$PSScriptRoot\runtime.sha256") {
        if ($s -notmatch '^([0-9A-F]{64})  ([A-Za-z0-9_.\\]+)$' -or $Matches[2].Contains('..')) { throw 'Invalid component manifest.' }
        $map[$Matches[2]] = $Matches[1]
    }
    return $map
}

function Assert-Digest([string]$File, [string]$Expected) {
    if (!(Test-Path -LiteralPath $File -PathType Leaf) -or (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash -ne $Expected) {
        throw "Missing or mismatched file: $File. Use the pinned release. Do not bypass verification."
    }
}

function Assert-Publisher([string]$File) {
    $sign = Get-AuthenticodeSignature -LiteralPath $File
    if ($sign.Status -ne 'Valid' -or $sign.SignerCertificate.GetNameInfo('SimpleName',$false) -ne 'Shenzhen Colorful Yugong Technology and Development Co., Ltd.') {
        throw "Unverified publisher: $File"
    }
}

function Assert-Runtime([string]$Root) {
    $map=Get-ComponentMap
    if (!(Test-Path -LiteralPath $Root -PathType Container)) { throw 'Run Initialize-iGame.ps1 for this runtime first.' }
    $q = New-Object 'System.Collections.Generic.Queue[string]'
    $q.Enqueue($Root)
    while ($q.Count -gt 0) {
        $d = $q.Dequeue()
        if ((Get-Item -LiteralPath $d -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Linked directories not allowed in runtime.'}
        foreach ($item in Get-ChildItem -LiteralPath $d -Force) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked files not allowed in runtime.' }
            if ($item.PSIsContainer) { $q.Enqueue($item.FullName); continue }
            if (!$map.ContainsKey($item.FullName.Substring($Root.Length+1))) {throw "Unexpected file: $($item.Name)"}
        }
    }
    foreach ($rel in $map.Keys) {
        $path = Join-Path $Root $rel
        Assert-Digest $path $map[$rel]
        if ($rel -match '\.(exe|dll)$') { Assert-Publisher $path }
    }
}

function New-PrivateWorkDirectory {
    $path = Join-Path ([IO.Path]::GetTempPath()) ('igame-' + [Guid]::NewGuid().ToString('N'))
    if (Test-Path -LiteralPath $path) { throw 'Scratch directory exists.' }
    return [IO.Directory]::CreateDirectory($path).FullName
}

function Clear-PrivateWorkDirectory([string]$Path) {
    $item=Get-Item -LiteralPath $Path -Force
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if ($item.Parent.FullName.TrimEnd('\') -ne $temp -or $item.Name -notmatch '^igame-[0-9a-f]{32}$' -or
        ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected scratch path.' }
    Remove-Item -LiteralPath $item.FullName -Recurse -Force
}
