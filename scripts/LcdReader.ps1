function Read-PanelState([IntPtr]$Handle) {
    $data=New-Object iGameAPI.Contracts.LCD.LcdData
    $method=[iGameAPI.LCD.CSharp.LCD].Assembly.GetType('iGameAPI.LCD.CSharp.LCDInterface').GetMethod('GetLCDInfo')
    $state=[object[]]@($Handle,$data)
    if (!$method.Invoke($null,$state)) {return $null}
    return $state[1]
}

function Read-CardProfile($Identity,[object[]]$Cards) {
    if (!$Identity.IsColorful) {return Get-LcdProfile $Identity $null 'Skipped'}
    try {$state=Read-PanelState $Cards[$Identity.Index].GPUHandle}
    catch {return Get-LcdProfile $Identity $null 'ProbeFailed'}
    return Get-LcdProfile $Identity $state
}

function Open-LcdReader([string]$Base,[string]$Key) {
    $boards=@()
    try {$boards=@(Read-NvidiaBoard (Get-SmiPath))}
    catch {
        if ($Key) {throw 'Cannot match -Key. Check the NVIDIA driver and nvidia-smi.'}
        Write-Verbose 'No NVIDIA telemetry. Keys and experimental controls unavailable.'
    }
    $env:PATH="$Base\iGameAPI;$env:SystemRoot\System32;$env:SystemRoot"
    [Environment]::CurrentDirectory=$Base
    foreach ($name in 'iGameAPI.Contracts','iGameCenter.Contracts','iGameAPI.NVAPI.CSharp','iGameAPI.LCD.CSharp') {
        $dll=[Reflection.Assembly]::LoadFrom("$Base\$name.dll")
        if ($dll.Location -ne "$Base\$name.dll") {throw 'Unexpected assembly location.'}
    }
    $opened=[iGameAPI.NVAPI.CSharp.NvCard]::LoadNVAPI()
    if (!$opened) {throw 'NVIDIA API unavailable.'}
    return $boards
}

function Get-LcdCatalog([object[]]$Cards,[object[]]$Boards) {
    for ($i=0;$i -lt $Cards.Count;$i++) {
        $id=Get-LcdIdentity $Cards[$i] $Boards
        $id | Add-Member -NotePropertyName Index -NotePropertyValue $i -PassThru
    }
}
