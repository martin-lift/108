#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateRange(1,27)][int[]]$Numbers=@(1..27),
    [ValidateRange(1,27)][int]$Pilot=9,
    [ValidateRange(1,8)][int]$ThrottleLimit=6,
    [string]$LayoutPath='D:\Install\VSDownload\VSOffline',
    [string]$CredentialHelper='C:\307\Credential-Helper.ps1',
    [string]$ReportRoot='',
    [switch]$ContinueAfterPilot,
    [switch]$CheckOnly
)
$ErrorActionPreference='Stop'
if (-not $ReportRoot) { $ReportRoot=Join-Path $PSScriptRoot 'Reports' }
$workerPath=Join-Path $PSScriptRoot 'Install-VisualStudio-Worker.ps1'
foreach($path in @($workerPath,$CredentialHelper,(Join-Path $LayoutPath 'Catalog.json'),(Join-Path $LayoutPath 'Response.json'),(Join-Path $LayoutPath 'VisualStudioSetup.exe'))){if(-not(Test-Path -LiteralPath $path -PathType Leaf)){throw "Missing: $path"}}
$catalog=Get-Content -LiteralPath (Join-Path $LayoutPath 'Catalog.json') -Raw|ConvertFrom-Json
$version=$catalog.info.productDisplayVersion
$signature=Get-AuthenticodeSignature -LiteralPath (Join-Path $LayoutPath 'VisualStudioSetup.exe')
if($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation'){throw 'Invalid Microsoft bootstrapper signature.'}
$manifest=@(Get-ChildItem -LiteralPath $LayoutPath -Recurse -File | ForEach-Object {[pscustomobject]@{Path=$_.FullName.Substring($LayoutPath.TrimEnd('\').Length+1);Bytes=$_.Length}})
$manifestJson=ConvertTo-Json -InputObject $manifest -Compress
$criticalHashes=@{}
foreach($file in @('VisualStudioSetup.exe','Catalog.json','Response.json','ChannelManifest.json')){$criticalHashes[$file]=(Get-FileHash -LiteralPath (Join-Path $LayoutPath $file) -Algorithm SHA256).Hash}
$hashJson=$criticalHashes|ConvertTo-Json -Compress
if($CheckOnly){[pscustomobject]@{Version=$version;Files=$manifest.Count;Bytes=($manifest|Measure-Object Bytes -Sum).Sum;Pilot=$Pilot;Targets=($Numbers -join ',');RolloutRequested=[bool]$ContinueAfterPilot;Signature=$signature.Status};return}
if(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Run as administrator.'}
. $CredentialHelper
Start-Service WinRM
$inputCredential=Get-ClassroomCredential
if($null -eq $inputCredential){throw 'Credential entry cancelled.'}
$runId=Get-Date -Format 'yyyyMMdd-HHmmss'
$reportDir=Join-Path $ReportRoot $runId
New-Item -ItemType Directory -Path $reportDir -Force|Out-Null
$reportPath=Join-Path $reportDir 'deployment.json'
$controllerPath=Join-Path $ReportRoot 'Current.json'
$state=[ordered]@{RunId=$runId;Started=(Get-Date).ToString('o');Updated='';Phase='Pilot';Version=$version;Pilot=$Pilot;Report=$reportPath;Results=@();Active=@();Reason=''}
$active=@();$results=@()
$options=New-PSSessionOption -OpenTimeout 15000 -OperationTimeout 60000
function Save-Controller {
    $state.Updated=(Get-Date).ToString('o');$state.Results=@($results|Sort-Object Computer);$state.Active=@($active|ForEach-Object {[pscustomobject]@{Computer=$_.Name;Stage=$_.Stage;RemoteDirectory=$_.RemoteDirectory}})
    $json=$state|ConvertTo-Json -Depth 10
    $json|Set-Content -LiteralPath $reportPath -Encoding UTF8
    $json|Set-Content -LiteralPath $controllerPath -Encoding UTF8
}
function Open-StudentSession([string]$Name){
    $credential=[pscredential]::new("$Name\108SU",$inputCredential.Password)
    $session=New-PSSession -ComputerName "$Name.local" -Credential $credential -SessionOption $options
    $actual=Invoke-Command -Session $session -ScriptBlock {$env:COMPUTERNAME}
    if($actual -ine $Name){Remove-PSSession $session;throw "Unexpected identity: $actual (expected $Name)"}
    return $session
}
function Start-StudentInstall([int]$Number){
    $name='307-Student-{0:D2}' -f $Number
    $session=$null
    try{
        $session=Open-StudentSession $name
        if ($Number -eq $Pilot) {
            Invoke-Command -Session $session -ArgumentList $name -ScriptBlock {
                param($expected)
                if($env:COMPUTERNAME -ine $expected){throw 'Identity mismatch'}
                $vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
                $instances=if(Test-Path -LiteralPath $vswhere){& $vswhere -all -prerelease -products '*' -format json -utf8|Out-String}else{'[]'}
                $logs=@(Get-ChildItem -LiteralPath "$env:SystemRoot\SystemTemp" -Filter 'dd_bootstrapper*.log' -ErrorAction SilentlyContinue|Sort-Object LastWriteTime -Descending|Select-Object -First 2|ForEach-Object {[pscustomobject]@{Path=$_.FullName;Tail=(Get-Content -LiteralPath $_.FullName -Tail 100|Out-String)}})
                [pscustomobject]@{Computer=$env:COMPUTERNAME;InstancesJson=$instances;InstallerProcesses=@(Get-Process -Name setup,vs_installer,vs_installershell -ErrorAction SilentlyContinue|Select-Object Name,Id);BootstrapperLogs=$logs}
            } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $reportDir ($name+'-preflight.json')) -Encoding UTF8
        }
        $remoteDirectory=Invoke-Command -Session $session -ArgumentList $name,$runId -ScriptBlock {
            param($expected,$run)
            if($env:COMPUTERNAME -ine $expected){throw 'Identity mismatch'}
            $directory=Join-Path $env:ProgramData ('Cabinet307\VisualStudioDeployment\'+$run)
            if(Test-Path -LiteralPath $directory){throw 'Run directory already exists; refusing to overwrite it.'}
            New-Item -ItemType Directory -Path $directory -Force|Out-Null
            $acl=New-Object Security.AccessControl.DirectorySecurity
            $acl.SetAccessRuleProtection($true,$false)
            foreach($sid in @('S-1-5-18','S-1-5-32-544')){$rule=New-Object Security.AccessControl.FileSystemAccessRule([Security.Principal.SecurityIdentifier]::new($sid),'FullControl','ContainerInherit,ObjectInherit','None','Allow');$acl.AddAccessRule($rule)}
            $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule([Security.Principal.SecurityIdentifier]::new('S-1-5-32-545'),'ReadAndExecute','ContainerInherit,ObjectInherit','None','Allow')))
            Set-Acl -LiteralPath $directory -AclObject $acl
            $directory
        }
        $layoutInfo=Invoke-Command -Session $session -ArgumentList $name,$version -ScriptBlock {
            param($expected,$version)
            if($env:COMPUTERNAME -ine $expected){throw 'Identity mismatch'}
            foreach($path in @('D:\Install\VSDownload\VSOffline','C:\Install\VSDownload\VSOffline','C:\307\Install\VSOffline','D:\307\Install\VSOffline','C:\307\Install\VSDownload\VSOffline','D:\307\Install\VSDownload\VSOffline')){
                $catalogPath=Join-Path $path 'Catalog.json'
                if(Test-Path -LiteralPath $catalogPath){$catalog=Get-Content -LiteralPath $catalogPath -Raw|ConvertFrom-Json;if($catalog.info.productDisplayVersion -eq $version){return [pscustomobject]@{Path=$path;NeedsCopy=$false}}}
            }
            foreach($drive in @('D:','C:')){
                $disk=Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='"+$drive+"'")
                if($disk -and $disk.DriveType -eq 3 -and $disk.FreeSpace -gt 6GB){return [pscustomobject]@{Path=($drive+'\307\Install\VSOffline-'+$version);NeedsCopy=$true}}
            }
            throw 'No local disk has 6 GB free to stage the offline layout.'
        }
        if($layoutInfo.NeedsCopy){
            $state.Reason="Copying offline layout to $name";Save-Controller
            $driveName='VS'+$Number
            $shareRoot='\\'+$name+'.local\'+$layoutInfo.Path.Substring(0,1)+'$'
            $credential=[pscredential]::new("$name\108SU",$inputCredential.Password)
            try{
                New-PSDrive -Name $driveName -PSProvider FileSystem -Root $shareRoot -Credential $credential -Scope Local |Out-Null
                $unc='\\'+$name+'.local\'+$layoutInfo.Path.Substring(0,1)+'$'+$layoutInfo.Path.Substring(2)
                $copyLog=Join-Path $reportDir ($name+'-copy.log')
                & robocopy.exe $LayoutPath $unc /E /Z /R:1 /W:2 /COPY:DAT /DCOPY:DA /XJ /NP /NFL /NDL /NJH /NJS ('/LOG:'+$copyLog)|Out-Null
                if($LASTEXITCODE -ge 8){throw "Offline package copy failed: robocopy $LASTEXITCODE"}
            }finally{Remove-PSDrive -Name $driveName -ErrorAction SilentlyContinue}
        }
        Invoke-Command -Session $session -ArgumentList $name,$layoutInfo.Path,$manifestJson,$hashJson -ScriptBlock {
            param($expected,$layout,$manifestJson,$hashJson)
            if($env:COMPUTERNAME -ine $expected){throw 'Identity mismatch'}
            $parsedManifest=$manifestJson|ConvertFrom-Json
            foreach($file in $parsedManifest){
                $path=Join-Path $layout $file.Path
                if(-not(Test-Path -LiteralPath $path -PathType Leaf) -or (Get-Item -LiteralPath $path).Length -ne $file.Bytes){throw "Missing or different package file: $path"}
            }
            $hashes=$hashJson|ConvertFrom-Json
            foreach($property in $hashes.PSObject.Properties){if((Get-FileHash -LiteralPath (Join-Path $layout $property.Name) -Algorithm SHA256).Hash -ne $property.Value){throw "Package hash mismatch: $($property.Name)"}}
        }
        $remoteWorker=Join-Path $remoteDirectory 'Install-VisualStudio-Worker.ps1'
        Copy-Item -LiteralPath $workerPath -Destination $remoteWorker -ToSession $session
        $taskName='Cabinet307-VisualStudio-'+$runId
        Invoke-Command -Session $session -ArgumentList $name,$remoteWorker,$layoutInfo.Path,$version,$remoteDirectory,$taskName -ScriptBlock {
            param($expected,$worker,$layout,$version,$directory,$task)
            if($env:COMPUTERNAME -ine $expected){throw 'Identity mismatch'}
            if(Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue){throw 'Deployment task already exists.'}
            $arguments='-NoProfile -ExecutionPolicy Bypass -File "'+$worker+'" -ExpectedName "'+$expected+'" -LayoutPath "'+$layout+'" -ExpectedVersion "'+$version+'" -RunDirectory "'+$directory+'"'
            $action=New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument $arguments -WorkingDirectory $directory
            $principal=New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
            $settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Hours 4) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
            Register-ScheduledTask -TaskName $task -Action $action -Principal $principal -Settings $settings|Out-Null
            Start-ScheduledTask -TaskName $task
        }
        $script:active+= [pscustomobject]@{Name=$name;Session=$session;RemoteDirectory=$remoteDirectory;TaskName=$taskName;Stage='Starting';Started=Get-Date;ReadErrors=0}
        $session=$null
    }catch{$script:results+=[pscustomobject]@{Computer=$name;Status='FAILED';Stage='ConnectionOrStaging';Reason=$_.Exception.Message;Position=$_.InvocationInfo.PositionMessage;Stack=$_.ScriptStackTrace}}
    finally{if($null -ne $session){Remove-PSSession $session -ErrorAction SilentlyContinue};$state.Reason='';Save-Controller}
}
function Update-Active {
    foreach($item in @($script:active)){
        try{
            $status=Invoke-Command -Session $item.Session -ArgumentList $item.Name,$item.RemoteDirectory,$item.TaskName -ScriptBlock {
                param($expected,$directory,$taskName)
                if($env:COMPUTERNAME -ine $expected){throw 'Identity mismatch'}
                $path=Join-Path $directory 'status.json'
                if(Test-Path -LiteralPath $path){Get-Content -LiteralPath $path -Raw|ConvertFrom-Json}
                else{$task=Get-ScheduledTask -TaskName $taskName;$info=Get-ScheduledTaskInfo -TaskName $taskName;if($task.State -ne 'Running' -and $info.LastRunTime -gt (Get-Date).AddDays(-1)){[pscustomobject]@{Computer=$env:COMPUTERNAME;Status='FAILED';Stage='WorkerStartup';Reason=('Scheduled task ended without a report: '+$info.LastTaskResult)}}}
            }
            $item.ReadErrors=0
            if($null -ne $status){$item.Stage=$status.Stage}
            if($null -ne $status -and $status.Status -in 'SUCCESS','FAILED'){
                $script:results+=$status
                Copy-Item -FromSession $item.Session -LiteralPath $item.RemoteDirectory -Destination (Join-Path $reportDir $item.Name) -Recurse
                Invoke-Command -Session $item.Session -ArgumentList $item.TaskName -ScriptBlock {param($taskName) Unregister-ScheduledTask -TaskName $taskName -Confirm:$false} -ErrorAction SilentlyContinue
                Remove-PSSession $item.Session
                $script:active=@($script:active|Where-Object {$_.Name -ne $item.Name})
            }
        }catch{
            $item.ReadErrors++;$item.Stage='ReadRetry: '+$_.Exception.Message
            if($item.ReadErrors -ge 5){
                $script:results+=[pscustomobject]@{Computer=$item.Name;Status='UNKNOWN';Stage='StatusRead';Reason=('Cannot read status; the machine-wide installer may still be running. '+$_.Exception.Message);RemoteDirectory=$item.RemoteDirectory}
                Remove-PSSession $item.Session -ErrorAction SilentlyContinue
                $script:active=@($script:active|Where-Object {$_.Name -ne $item.Name})
            }
        }
    }
    Save-Controller
}
try{
    Save-Controller
    Start-StudentInstall $Pilot
    while($active.Count){Start-Sleep -Seconds 10;Update-Active}
    $pilotName='307-Student-{0:D2}' -f $Pilot
    if(-not @($results|Where-Object {$_.Computer -ieq $pilotName -and $_.Status -eq 'SUCCESS'}).Count){$state.Phase='STOPPED_PILOT_FAILED';$state.Reason='No other computers were installed because pilot installation and C# verification did not pass.';Save-Controller;return}
    if(-not $ContinueAfterPilot){$state.Phase='PilotComplete';$state.Reason='Pilot passed. Rollout was not requested.';Save-Controller;return}
    $state.Phase='Rollout';Save-Controller
    foreach($number in @($Numbers|Where-Object {$_ -ne $Pilot}|Sort-Object -Unique)){
        while($active.Count -ge $ThrottleLimit){Start-Sleep -Seconds 10;Update-Active}
        Start-StudentInstall $number
        Update-Active
    }
    while($active.Count){Start-Sleep -Seconds 10;Update-Active}
    $state.Phase='Complete';Save-Controller
}catch{$state.Phase='CONTROLLER_ERROR';$state.Reason=$_.Exception.Message;Save-Controller}
finally{
    foreach($item in $active){Remove-PSSession $item.Session -ErrorAction SilentlyContinue}
    $inputCredential.Password.Dispose()
}
