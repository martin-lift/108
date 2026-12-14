$ErrorActionPreference='Stop'
. "$PSScriptRoot\GameProcesses.ps1"
$name='Agent108Test-'+[guid]::NewGuid().ToString('N')
$result=& (Get-ClassroomGameStopCommand) $env:COMPUTERNAME 'OTHER' -Patterns @("$name | package-contains=NoSuchPackage")
if($result.Stopped -ne 0){throw 'Native smoke test unexpectedly stopped a process'}
$current=[Diagnostics.Process]::GetCurrentProcess()
try {
    $package=[Agent108.ProcessPackage]::Read($current.Handle)
    if($package){throw 'Unpackaged PowerShell unexpectedly has package identity'}
} finally {$current.Dispose()}
'PASS: native Windows API compiled; unpackaged process detected; no processes stopped'
