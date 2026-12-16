#Requires -Version 5.1
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$reportRoot=Join-Path $root 'Reports'
New-Item -ItemType Directory -Path $reportRoot -Force|Out-Null
$launcherReport=Join-Path $reportRoot 'Launcher.json'
$signal=Join-Path $root 'RetryPilot.signal'
function Save-Launcher([string]$Status,[string]$Reason=''){
    [pscustomobject]@{Status=$Status;Updated=(Get-Date).ToString('o');Reason=$Reason;ProcessId=$PID}|ConvertTo-Json|Set-Content -LiteralPath $launcherReport -Encoding UTF8
}
try{
    Save-Launcher 'Starting'
    . 'C:\307\Credential-Helper.ps1'
    Initialize-ClassroomCredentialCache
    do{
        $attemptStarted=Get-Date
        Save-Launcher 'AwaitingCredentialOrRunning'
        & (Join-Path $root 'Install-Classroom-VisualStudio.ps1')
        $status=Get-Content -LiteralPath (Join-Path $reportRoot 'Current.json') -Raw|ConvertFrom-Json
        if($status.Phase -ne 'STOPPED_PILOT_FAILED'){Save-Launcher 'Complete';break}
        Save-Launcher 'AwaitingPilotRetry' $status.Reason
        $deadline=(Get-Date).AddMinutes(30)
        while((Get-Date) -lt $deadline){
            if((Test-Path -LiteralPath $signal) -and (Get-Item -LiteralPath $signal).LastWriteTime -gt $attemptStarted){break}
            Start-Sleep -Seconds 3
        }
        if((Get-Date) -ge $deadline){Save-Launcher 'Stopped' 'No pilot retry was requested within 30 minutes.';break}
    }while($true)
}catch{Save-Launcher 'Failed' ($_.Exception.Message+"`n"+$_.InvocationInfo.PositionMessage+"`n"+$_.ScriptStackTrace)}
finally{Clear-ClassroomCredentialCache}
