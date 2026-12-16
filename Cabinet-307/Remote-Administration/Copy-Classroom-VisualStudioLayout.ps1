#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateRange(1,27)][int[]]$Numbers=@(1,13,25,27),
    [string]$LayoutPath='D:\Install\VSDownload\VSOffline',
    [string]$Destination='C:\307\Install\VSOffline',
    [string]$PilotRunDirectory='',
    [ValidatePattern('^[A-Za-z0-9-]+$')][string]$ReportPrefix='Copy',
    [switch]$CheckOnly
)
$ErrorActionPreference='Stop'
if($Destination -notmatch '^[CD]:\\307\\Install\\[^.][^:]*$' -or $Destination -match '\.\.') {throw 'Destination must stay under C:\307\Install or D:\307\Install.'}
$catalog=Get-Content -LiteralPath (Join-Path $LayoutPath 'Catalog.json') -Raw|ConvertFrom-Json
$signature=Get-AuthenticodeSignature -LiteralPath (Join-Path $LayoutPath 'VisualStudioSetup.exe')
if($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation'){throw 'Invalid Microsoft bootstrapper signature.'}
$manifest=@(Get-ChildItem -LiteralPath $LayoutPath -Recurse -File|ForEach-Object {[pscustomobject]@{Path=$_.FullName.Substring($LayoutPath.TrimEnd('\').Length+1);Bytes=$_.Length;SHA256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash}})
$manifestJson=ConvertTo-Json -InputObject $manifest -Compress
$totalBytes=($manifest|Measure-Object Bytes -Sum).Sum
if($CheckOnly){[pscustomobject]@{Version=$catalog.info.productDisplayVersion;Files=$manifest.Count;Bytes=$totalBytes;Destination=$Destination;Targets=($Numbers -join ',');SHA256='All files'};return}
$reportRoot=Join-Path $PSScriptRoot 'Reports'
New-Item -ItemType Directory -Path $reportRoot -Force|Out-Null
$runId=Get-Date -Format 'yyyyMMdd-HHmmss'
$reportPath=Join-Path $reportRoot ($ReportPrefix+'-'+$runId+'.json')
$currentPath=Join-Path $reportRoot ($ReportPrefix+'-Current.json')
$state=[ordered]@{RunId=$runId;Phase='AwaitingCredential';Updated='';Version=$catalog.info.productDisplayVersion;Source=$LayoutPath;Destination=$Destination;Files=$manifest.Count;Bytes=$totalBytes;Report=$reportPath;Active=@();Results=@();Pilot=$null;Reason=''}
$active=@();$results=@();$pilotSession=$null;$inputCredential=$null
function Save-CopyState {
    $state.Updated=(Get-Date).ToString('o');$state.Active=@($active|ForEach-Object {[pscustomobject]@{Computer=$_.Name;Stage='Copying';Destination=$_.Destination}});$state.Results=@($results|Sort-Object Computer)
    $json=$state|ConvertTo-Json -Depth 10;$json|Set-Content -LiteralPath $reportPath -Encoding UTF8;$json|Set-Content -LiteralPath $currentPath -Encoding UTF8
}
function Open-VerifiedSession([string]$Name){
    $credential=[pscredential]::new("$Name\108SU",$inputCredential.Password)
    $session=New-PSSession -ComputerName "$Name.local" -Credential $credential -SessionOption (New-PSSessionOption -OpenTimeout 15000 -OperationTimeout 120000)
    $actual=Invoke-Command -Session $session -ScriptBlock {$env:COMPUTERNAME}
    if($actual -ine $Name){Remove-PSSession $session;throw "Unexpected identity: $actual (expected $Name)"}
    return $session
}
function Read-Pilot {
    if($null -eq $pilotSession){return}
    try{
        $status=Invoke-Command -Session $pilotSession -ArgumentList $PilotRunDirectory -ScriptBlock {
            param($directory)
            if($env:COMPUTERNAME -ine '307-Student-09'){throw 'Pilot identity mismatch'}
            $path=Join-Path $directory 'status.json'
            if(Test-Path -LiteralPath $path){Get-Content -LiteralPath $path -Raw|ConvertFrom-Json}
        }
        if($status){$state.Pilot=$status}
        if($status.Status -in 'SUCCESS','FAILED'){
            Copy-Item -FromSession $pilotSession -LiteralPath $PilotRunDirectory -Destination (Join-Path $reportRoot ('Pilot09-'+$runId)) -Recurse
            $taskName='Cabinet307-VisualStudio-'+(Split-Path -Path $PilotRunDirectory -Leaf)
            Invoke-Command -Session $pilotSession -ArgumentList $taskName -ScriptBlock {param($task) Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue}
            Remove-PSSession $pilotSession;$script:pilotSession=$null
        }
    }catch{$state.Pilot=[pscustomobject]@{Status='UNKNOWN';Reason=$_.Exception.Message}}
}
function Finish-Copies {
    foreach($item in @($script:active)){
        $item.Process.Refresh()
        if(-not $item.Process.HasExited){continue}
        try{
            $item.Process.WaitForExit();$code=$item.Process.ExitCode
            if($code -ge 8){throw "Robocopy exit code: $code"}
            $verified=Invoke-Command -Session $item.Session -ArgumentList $item.Name,$item.Destination,$manifestJson -ScriptBlock {
                param($expected,$directory,$manifestJson)
                if($env:COMPUTERNAME -ine $expected){throw 'Identity mismatch'}
                $files=$manifestJson|ConvertFrom-Json;$count=0
                foreach($file in $files){
                    $path=Join-Path $directory $file.Path
                    if(-not(Test-Path -LiteralPath $path -PathType Leaf) -or (Get-Item -LiteralPath $path).Length -ne $file.Bytes){throw "Missing or wrong length: $path"}
                    if((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $file.SHA256){throw "SHA256 mismatch: $path"}
                    $count++
                }
                $count
            }
                $script:results+=[pscustomobject]@{Computer=$item.Name;Status='COPIED_VERIFIED';Path=$item.Destination;VerifiedFiles=[int]$verified;Bytes=$totalBytes;RobocopyExitCode=$code}
        }catch{$script:results+=[pscustomobject]@{Computer=$item.Name;Status='FAILED';Path=$item.Destination;Reason=$_.Exception.Message}}
        finally{
            if($item.ShareName){Invoke-Command -Session $item.Session -ArgumentList $item.ShareName -ScriptBlock {param($share) Remove-SmbShare -Name $share -Force -ErrorAction SilentlyContinue} -ErrorAction SilentlyContinue}
            Remove-PSDrive -Name $item.DriveName -ErrorAction SilentlyContinue
            Remove-PSSession $item.Session -ErrorAction SilentlyContinue
            $script:active=@($script:active|Where-Object {$_.Name -ne $item.Name})
        }
    }
    Read-Pilot;Save-CopyState
}
try{
    Save-CopyState
    . 'C:\307\Credential-Helper.ps1'
    Start-Service WinRM
    $inputCredential=Get-ClassroomCredential
    if($null -eq $inputCredential){throw 'Credential entry cancelled'}
    $state.Phase='Copying';Save-CopyState
    if($PilotRunDirectory){try{$pilotSession=Open-VerifiedSession '307-Student-09';Read-Pilot}catch{$state.Pilot=[pscustomobject]@{Status='UNKNOWN';Reason=$_.Exception.Message}}}
    foreach($number in @($Numbers|Sort-Object -Unique)){
        $name='307-Student-{0:D2}' -f $number;$session=$null;$driveName='VSLayout'+$number;$shareName=''
        try{
            $session=Open-VerifiedSession $name
            $catalogHash=($manifest|Where-Object {$_.Path -eq 'Catalog.json'}).SHA256
            $existing=Invoke-Command -Session $session -ArgumentList $name,$Destination,$totalBytes,$number,$catalogHash -ScriptBlock {
                param($expected,$destination,$bytes,$number,$catalogHash)
                if($env:COMPUTERNAME -ine $expected){throw 'Identity mismatch'}
                if($number -eq 27){foreach($path in @('D:\Install\VSDownload\VSOffline','C:\Install\VSDownload\VSOffline','C:\307\Install\VSOffline','D:\307\Install\VSOffline')){if(Test-Path -LiteralPath (Join-Path $path 'Catalog.json')){return $path}}}
                $drive=$destination.Substring(0,2)
                $disk=Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='"+$drive+"'")
                if(-not $disk -or $disk.FreeSpace -lt ($bytes+512MB)){throw "Insufficient free space on $drive for package copy; no files removed."}
                if(Test-Path -LiteralPath $destination){
                    $catalog=Join-Path $destination 'Catalog.json'
                    if((Test-Path -LiteralPath $catalog) -and (Get-FileHash -LiteralPath $catalog -Algorithm SHA256).Hash -ne $catalogHash){throw 'Destination contains a different package; not overwritten.'}
                }
                New-Item -ItemType Directory -Path $destination -Force|Out-Null
                return ''
            }
            if($existing){$results+=[pscustomobject]@{Computer=$name;Status='PACKAGE_ALREADY_PRESENT';Path=[string]$existing};Remove-PSSession $session;$session=$null;Save-CopyState;continue}
            $credential=[pscredential]::new("$name\108SU",$inputCredential.Password)
            $shareRoot='\\'+$name+'.local\'+$Destination.Substring(0,1)+'$'
            $unc=$shareRoot+$Destination.Substring(2)
            try{New-PSDrive -Name $driveName -PSProvider FileSystem -Root $shareRoot -Credential $credential -Scope Script -ErrorAction Stop|Out-Null}
            catch{
                $shareName='VS307-'+$runId+'-'+$number
                Invoke-Command -Session $session -ArgumentList $name,$Destination,$shareName -ScriptBlock {
                    param($expected,$directory,$share)
                    if($env:COMPUTERNAME -ine $expected){throw 'Identity mismatch'}
                    $account=$env:COMPUTERNAME+'\108SU'
                    $acl=Get-Acl -LiteralPath $directory
                    $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($account,'Modify','ContainerInherit,ObjectInherit','None','Allow')))
                    Set-Acl -LiteralPath $directory -AclObject $acl
                    New-SmbShare -Name $share -Path $directory -ChangeAccess $account|Out-Null
                }
                $shareRoot='\\'+$name+'.local\'+$shareName;$unc=$shareRoot
                New-PSDrive -Name $driveName -PSProvider FileSystem -Root $shareRoot -Credential $credential -Scope Script -ErrorAction Stop|Out-Null
            }
            $logPath=Join-Path $reportRoot ($runId+'-'+$name+'-copy.log')
            $arguments='"'+$LayoutPath+'" "'+$unc+'" /E /Z /R:1 /W:2 /COPY:DAT /DCOPY:DA /XJ /NP /NFL /NDL /NJH /NJS /MT:4 /LOG:"'+$logPath+'"'
            $startInfo=New-Object Diagnostics.ProcessStartInfo
            $startInfo.FileName='robocopy.exe';$startInfo.Arguments=$arguments;$startInfo.UseShellExecute=$false;$startInfo.CreateNoWindow=$true
            $process=New-Object Diagnostics.Process;$process.StartInfo=$startInfo
            if(-not $process.Start()){throw 'Cannot start robocopy'}
            $active+=[pscustomobject]@{Name=$name;Session=$session;DriveName=$driveName;ShareName=$shareName;Process=$process;Destination=$Destination}
            $session=$null;Save-CopyState
        }catch{$results+=[pscustomobject]@{Computer=$name;Status='FAILED';Reason=$_.Exception.Message};if($shareName -and $session){Invoke-Command -Session $session -ArgumentList $shareName -ScriptBlock {param($share) Remove-SmbShare -Name $share -Force -ErrorAction SilentlyContinue} -ErrorAction SilentlyContinue};Remove-PSDrive -Name $driveName -ErrorAction SilentlyContinue}
        finally{if($null -ne $session){Remove-PSSession $session -ErrorAction SilentlyContinue}}
        Finish-Copies
    }
    while($active.Count){Start-Sleep -Seconds 10;Finish-Copies}
    $state.Phase='CopiesComplete';Save-CopyState
    if($pilotSession){$state.Phase='CopiesCompleteWatchingPilot';Save-CopyState;while($pilotSession){Start-Sleep -Seconds 10;Read-Pilot;Save-CopyState}}
    $state.Phase='Complete';Save-CopyState
}catch{$state.Phase='ERROR';$state.Reason=$_.Exception.Message;Save-CopyState}
finally{
    foreach($item in $active){Remove-PSSession $item.Session -ErrorAction SilentlyContinue;Remove-PSDrive -Name $item.DriveName -ErrorAction SilentlyContinue}
    if($pilotSession){Remove-PSSession $pilotSession -ErrorAction SilentlyContinue}
    if($inputCredential){$inputCredential.Password.Dispose()}
}
