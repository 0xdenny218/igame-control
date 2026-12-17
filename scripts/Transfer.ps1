# This helper expects a fresh LCD2 object plus prevalidated, staged media.
function Send-LcdPayload($panel, [string]$staged, [bool]$animated, $report) {
    $panel.UploadImage($staged,$animated)
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $seen=$false
    $last=-10
    do {
        Start-Sleep -Milliseconds 250
        $pct=$panel.UploadPercent
        $code=$panel.UploadResult
        if ($code -eq -1 -or $pct -gt 0) {$seen=$true}
        if ($pct -ge $last+10) {Write-Verbose "LCD transfer $pct%"; $last=$pct}
        if ($code -ne -1 -and ($seen -or $code -ne 0 -or $timer.Elapsed.TotalSeconds -gt 5)) {break}
        if ($timer.Elapsed.TotalSeconds -gt 600) {throw 'LCD transfer timed out. Inspect panel before another request.'}
    } while ($true)
    Start-Sleep -Milliseconds 1800
    $report['UploadPercent']=$panel.UploadPercent
    $report['UploadResult']=$panel.UploadResult
    if ($panel.UploadPercent -ne 100 -or $panel.UploadResult -ne 0) {
        throw "Transfer not confirmed ($($panel.UploadPercent)%, result $($panel.UploadResult)). Stop and inspect."
    }
}
