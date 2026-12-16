#Requires -Version 5.1
[CmdletBinding()]
param([switch]$CheckOnly)
$ErrorActionPreference='Stop'
$name='307-Student-09'
$menu='C:\307\Teacher-Menu.ps1'
$sourceProject='C:\ProgramData\Cabinet307\VisualStudioDeployment\20261216-134708\CSharpSmokeTest'
$ide='C:\Program Files\Microsoft Visual Studio\18\Community\Common7\IDE\devenv.exe'
$runId=Get-Date -Format 'yyyyMMdd-HHmmss'
$destination='C:\Users\Public\Documents\CSharpSmokeTest-307-'+$runId
$solution=$destination+'\CSharpSmokeTest.sln'
$program=$destination+'\Program.cs'
$tokens=$null; $errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseFile($menu,[ref]$tokens,[ref]$errors)
if($errors){throw ($errors|Out-String)}
$function=$ast.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-ClassroomWebsiteCommand'},$true)
if(-not $function){throw 'The existing interactive console launcher was not found in Teacher-Menu.ps1.'}
. ([scriptblock]::Create($function.Extent.Text))
$remoteText=(Get-ClassroomWebsiteCommand).ToString()
$oldLaunch="Start-Process -FilePath 'https://martin-lift.github.io/108/' -ErrorAction Stop"
$newLaunch=@'
Start-Process -FilePath '__IDE__' -ArgumentList '"__SOLUTION__" /Command "File.OpenFile __PROGRAM__"' -WorkingDirectory '__DESTINATION__' -ErrorAction Stop
'@
$newLaunch=$newLaunch.Replace('__IDE__',$ide).Replace('__SOLUTION__',$solution).Replace('__PROGRAM__',$program).Replace('__DESTINATION__',$destination)
$sidLine='$sid = $account.Translate([Security.Principal.SecurityIdentifier]).Value'
if(-not $remoteText.Contains($oldLaunch) -or -not $remoteText.Contains($sidLine)){throw 'The existing console launcher changed; no remote action was taken.'}
$prepare=@'
        $source='__SOURCE__'
        $destination='__DESTINATION__'
        if(-not(Test-Path -LiteralPath '__IDE__' -PathType Leaf)){throw 'Visual Studio executable is missing.'}
        if(Test-Path -LiteralPath $destination){throw 'Demo directory already exists; it was not overwritten.'}
        foreach($file in @('CSharpSmokeTest.sln','CSharpSmokeTest.csproj','Program.cs','NuGet.Config','global.json')){
            if(-not(Test-Path -LiteralPath (Join-Path $source $file) -PathType Leaf)){throw "Missing tested project file: $file"}
        }
        New-Item -ItemType Directory -Path $destination|Out-Null
        foreach($file in @('CSharpSmokeTest.sln','CSharpSmokeTest.csproj','Program.cs','NuGet.Config','global.json')){
            Copy-Item -LiteralPath (Join-Path $source $file) -Destination (Join-Path $destination $file)
        }
        $acl=Get-Acl -LiteralPath $destination
        $rule=New-Object Security.AccessControl.FileSystemAccessRule([Security.Principal.SecurityIdentifier]::new($sid),'Modify','ContainerInherit,ObjectInherit','None','Allow')
        $acl.AddAccessRule($rule)
        Set-Acl -LiteralPath $destination -AclObject $acl
'@
$prepare=$prepare.Replace('__SOURCE__',$sourceProject).Replace('__DESTINATION__',$destination).Replace('__IDE__',$ide)
$remoteText=$remoteText.Replace($oldLaunch,$newLaunch)
$remoteText=$remoteText.Replace($sidLine,($sidLine+"`r`n"+$prepare))
$remoteText=$remoteText.Replace('https://martin-lift.github.io/108/',$solution).Replace('Cabinet307-OpenWebsite-','Cabinet307-OpenVisualStudio-')
$remoteText=$remoteText.Replace('open the school website once','open the Visual Studio C# demo once').Replace('Browser','Visual Studio').Replace('browser','Visual Studio').Replace('URL','project').Replace('Page loading is not verified.','Interactive process confirmation follows.')
$remoteTokens=$null; $remoteErrors=$null
[void][System.Management.Automation.Language.Parser]::ParseInput($remoteText,[ref]$remoteTokens,[ref]$remoteErrors)
if($remoteErrors){throw ($remoteErrors|Out-String)}
if($CheckOnly){[pscustomobject]@{Computer=$name;Source=$sourceProject;Destination=$destination;Project=$solution;Launcher='Existing Teacher-Menu interactive console token';Parse='PASS'};return}
$reportRoot=Join-Path $PSScriptRoot 'Reports'
New-Item -ItemType Directory -Path $reportRoot -Force|Out-Null
$reportPath=Join-Path $reportRoot 'Open09-Current.json'
$state=[ordered]@{Computer=$name;Status='AwaitingCredential';Updated=(Get-Date).ToString('o');Project=$solution;Program=$program;Result=$null;Processes=@();Reason=''}
function Save-OpenState{$state.Updated=(Get-Date).ToString('o');$state|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $reportPath -Encoding UTF8}
$session=$null; $inputCredential=$null
try{
    Save-OpenState
    . 'C:\307\Credential-Helper.ps1'
    Start-Service WinRM
    $inputCredential=Get-ClassroomCredential
    if($null -eq $inputCredential){throw 'Credential entry cancelled.'}
    $credential=[pscredential]::new("$name\108SU",$inputCredential.Password)
    $session=New-PSSession -ComputerName "$name.local" -Credential $credential -SessionOption (New-PSSessionOption -OpenTimeout 15000 -OperationTimeout 60000)
    $actual=Invoke-Command -Session $session -ScriptBlock {$env:COMPUTERNAME}
    if($actual -ine $name){throw "Unexpected remote identity: $actual"}
    $state.Status='Opening';Save-OpenState
    $state.Result=Invoke-Command -Session $session -ScriptBlock ([scriptblock]::Create($remoteText)) -ArgumentList $name
    if($state.Result.Status -ne 'LAUNCH_REQUESTED'){throw ($state.Result.Status+': '+$state.Result.Notes)}
    $processes=@()
    for($attempt=0;$attempt -lt 30;$attempt++){
        $processes=@(Invoke-Command -Session $session -ArgumentList $name -ScriptBlock {
            param($expected)
            if($env:COMPUTERNAME -ine $expected){throw 'Identity mismatch'}
            $console=[Cabinet307.WebsiteConsole]::Read()
            Get-CimInstance Win32_Process -Filter "Name='devenv.exe'"|Where-Object {$_.SessionId -eq $console.SessionId -and $_.SessionId -gt 0}|Select-Object ProcessId,SessionId,ExecutablePath,CommandLine,CreationDate
        })
        if($processes.Count){break}
        Start-Sleep -Seconds 1
    }
    $state.Processes=$processes
    $state.Status=if($processes.Count){'OPENED_IN_USER_SESSION'}else{'LAUNCH_REQUESTED'}
    Save-OpenState
}catch{$state.Status='ERROR';$state.Reason=$_.Exception.Message;Save-OpenState}
finally{if($session){Remove-PSSession $session -ErrorAction SilentlyContinue};if($inputCredential){$inputCredential.Password.Dispose()}}
