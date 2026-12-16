#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$ExpectedName,
    [Parameter(Mandatory=$true)][string]$LayoutPath,
    [Parameter(Mandatory=$true)][string]$ExpectedVersion,
    [Parameter(Mandatory=$true)][string]$RunDirectory
)
$ErrorActionPreference = 'Stop'
if ($ExpectedName -notmatch '^307-Student-(0[1-9]|1[0-9]|2[0-7])$' -or $env:COMPUTERNAME -ine $ExpectedName) {
    throw "Unexpected computer: $env:COMPUTERNAME; expected $ExpectedName"
}
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Machine-wide installation requires administrator rights.'
}
New-Item -ItemType Directory -Path $RunDirectory -Force | Out-Null
$statusPath = Join-Path $RunDirectory 'status.json'
$state = [ordered]@{ Computer=$env:COMPUTERNAME; Status='RUNNING'; Stage='Preflight'; Started=(Get-Date).ToString('o'); Updated=''; Layout=$LayoutPath; ExpectedVersion=$ExpectedVersion; InstallExitCode=$null; Version=''; InstallPath=''; CSharpOutput=''; IdeBuildExitCode=$null; RebootRequired=$false; Reason='' }
function Save-State([string]$Stage) {
    $state.Stage=$Stage; $state.Updated=(Get-Date).ToString('o')
    $state | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $statusPath -Encoding UTF8
}
function Invoke-LoggedProcess([string]$Executable, [string]$Arguments, [string]$Name, [string]$WorkingDirectory) {
    $out=Join-Path $RunDirectory ($Name+'.stdout.log')
    $err=Join-Path $RunDirectory ($Name+'.stderr.log')
    $startInfo=New-Object Diagnostics.ProcessStartInfo
    $startInfo.FileName=$Executable; $startInfo.Arguments=$Arguments; $startInfo.WorkingDirectory=$WorkingDirectory
    $startInfo.UseShellExecute=$false; $startInfo.CreateNoWindow=$true
    $startInfo.RedirectStandardOutput=$true; $startInfo.RedirectStandardError=$true
    $process=New-Object Diagnostics.Process; $process.StartInfo=$startInfo
    if (-not $process.Start()) { throw "Unable to start $Executable" }
    $stdout=$process.StandardOutput.ReadToEndAsync(); $stderr=$process.StandardError.ReadToEndAsync()
    while (-not $process.WaitForExit(15000)) { Save-State $state.Stage }
    $process.WaitForExit()
    $exitCode=$process.ExitCode; $output=$stdout.GetAwaiter().GetResult(); $errorOutput=$stderr.GetAwaiter().GetResult()
    $output | Set-Content -LiteralPath $out -Encoding UTF8
    $errorOutput | Set-Content -LiteralPath $err -Encoding UTF8
    $process.Dispose()
    [pscustomobject]@{ ExitCode=$exitCode; Output=$output; ErrorOutput=$errorOutput }
}
try {
    Save-State 'Preflight'
    $bootstrapper=Join-Path $LayoutPath 'VisualStudioSetup.exe'
    $catalog=Get-Content -LiteralPath (Join-Path $LayoutPath 'Catalog.json') -Raw | ConvertFrom-Json
    if ($catalog.info.productDisplayVersion -ne $ExpectedVersion) { throw 'Unexpected layout version.' }
    $response=Get-Content -LiteralPath (Join-Path $LayoutPath 'Response.json') -Raw | ConvertFrom-Json
    if ($response.productId -ne 'Microsoft.VisualStudio.Product.Community' -or ($response.add -join ',') -notmatch 'Microsoft.VisualStudio.Workload.ManagedDesktop') { throw 'The layout is not Community with .NET desktop development.' }
    $signature=Get-AuthenticodeSignature -LiteralPath $bootstrapper
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { throw 'Invalid Microsoft bootstrapper signature.' }
    $vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    $existing=@()
    if (Test-Path -LiteralPath $vswhere) { $existing=(& $vswhere -all -prerelease -products Microsoft.VisualStudio.Product.Community -format json -utf8 | Out-String) | ConvertFrom-Json; $existing=@($existing | Where-Object { $null -ne $_ }) }
    if ($existing.Count -gt 1) { throw 'Multiple Community instances; manual review required.' }
    $installPath=Join-Path $env:ProgramFiles 'Microsoft Visual Studio\18\Community'
    if ($existing.Count) {
        if ($existing[0].catalog.productDisplayVersion -ne $ExpectedVersion) { throw 'A different Community version is already installed; it was not changed.' }
        $installPath=$existing[0].installationPath
    } else {
        $drive=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
        if ($drive.FreeSpace -lt 12GB) { throw ('Less than 12 GB free on C: ('+[math]::Round($drive.FreeSpace/1GB,1)+' GB). No files were removed.') }
        if (Get-Process -Name setup,vs_installer,vs_installershell -ErrorAction SilentlyContinue) { throw 'Another Visual Studio installer is already running.' }
        $state.InstallPath=$installPath
        Save-State 'Installing'
        $arguments='--quiet --norestart --wait --noWeb --noUpdateInstaller --installPath "'+$installPath+'" --channelUri "'+(Join-Path $LayoutPath 'ChannelManifest.json')+'" --add Microsoft.VisualStudio.Workload.ManagedDesktop --includeRecommended --addProductLang en-US'
        $install=Invoke-LoggedProcess $bootstrapper $arguments 'install' $LayoutPath
        $state.InstallExitCode=$install.ExitCode
        $state.RebootRequired=($install.ExitCode -eq 3010)
        if ($install.ExitCode -notin 0,3010) { throw "Visual Studio installer exit code: $($install.ExitCode). See installer logs in the SYSTEM TEMP folder and $RunDirectory." }
    }
    Save-State 'ValidatingInstallation'
    $instances=(& $vswhere -all -products Microsoft.VisualStudio.Product.Community -requires Microsoft.VisualStudio.Workload.ManagedDesktop -format json -utf8 | Out-String) | ConvertFrom-Json
    $instance=@($instances | Where-Object { $_.installationPath -ieq $installPath -and $_.catalog.productDisplayVersion -eq $ExpectedVersion -and $_.isComplete -and $_.isLaunchable })
    if ($instance.Count -ne 1) { throw 'Complete, launchable Community instance with .NET desktop workload was not confirmed.' }
    $state.Version=$instance[0].catalog.productDisplayVersion; $state.InstallPath=$installPath
    $devenv=Join-Path $installPath 'Common7\IDE\devenv.exe'
    $devenvCom=Join-Path $installPath 'Common7\IDE\devenv.com'
    $msbuild=Join-Path $installPath 'MSBuild\Current\Bin\MSBuild.exe'
    foreach ($file in @($devenv,$devenvCom,$msbuild)) { if (-not (Test-Path -LiteralPath $file)) { throw "Missing installed tool: $file" } }
    $shortcutPath=Join-Path ([Environment]::GetFolderPath('CommonPrograms')) 'Visual Studio Community.lnk'
    if (-not (Test-Path -LiteralPath $shortcutPath)) {
        $shell=New-Object -ComObject WScript.Shell
        $shortcut=$shell.CreateShortcut($shortcutPath); $shortcut.TargetPath=$devenv; $shortcut.WorkingDirectory=Split-Path $devenv; $shortcut.Description='Visual Studio Community - C# and .NET'; $shortcut.Save()
    }
    Save-State 'BuildingCSharp'
    $dotnet=Join-Path $env:ProgramFiles 'dotnet\dotnet.exe'
    if (-not (Test-Path -LiteralPath $dotnet)) { throw 'Machine-wide .NET SDK not found.' }
    $env:DOTNET_CLI_TELEMETRY_OPTOUT='1'; $env:DOTNET_SKIP_FIRST_TIME_EXPERIENCE='1'; $env:DOTNET_NOLOGO='1'
    $sdks=@(& $dotnet --list-sdks)
    $sdk=@($sdks | Where-Object { $_ -match '^\d+\.\d+\.\d+\s' } | Sort-Object { [version](($_ -split '\s')[0]) } -Descending | Select-Object -First 1)
    if (-not $sdk.Count) { throw 'No stable .NET SDK is installed.' }
    $sdkVersion=($sdk[0] -split '\s')[0]; $framework='net'+([version]$sdkVersion).Major+'.0'
    $projectDir=Join-Path $RunDirectory 'CSharpSmokeTest'; New-Item -ItemType Directory -Path $projectDir -Force | Out-Null
    '<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><OutputType>Exe</OutputType><TargetFramework>'+ $framework +'</TargetFramework><ImplicitUsings>enable</ImplicitUsings><Nullable>enable</Nullable></PropertyGroup></Project>' | Set-Content -LiteralPath (Join-Path $projectDir 'CSharpSmokeTest.csproj') -Encoding UTF8
    'using System; class Program { static void Main() { int a = 17; int b = 25; Console.WriteLine("CSharp OK: " + (a + b)); } }' | Set-Content -LiteralPath (Join-Path $projectDir 'Program.cs') -Encoding UTF8
    '<?xml version="1.0" encoding="utf-8"?><configuration><packageSources><clear /></packageSources></configuration>' | Set-Content -LiteralPath (Join-Path $projectDir 'NuGet.Config') -Encoding UTF8
    '{"sdk":{"version":"'+$sdkVersion+'","rollForward":"disable"}}' | Set-Content -LiteralPath (Join-Path $projectDir 'global.json') -Encoding UTF8
    $solution=@'
Microsoft Visual Studio Solution File, Format Version 12.00
# Visual Studio Version 17
VisualStudioVersion = 17.0.31903.59
MinimumVisualStudioVersion = 10.0.40219.1
Project("{FAE04EC0-301F-11D3-BF4B-00C04F79EFBC}") = "CSharpSmokeTest", "CSharpSmokeTest.csproj", "{D413A817-A2A1-4D56-88E8-593B14CC9244}"
EndProject
Global
 GlobalSection(SolutionConfigurationPlatforms) = preSolution
  Release|Any CPU = Release|Any CPU
 EndGlobalSection
 GlobalSection(ProjectConfigurationPlatforms) = postSolution
  {D413A817-A2A1-4D56-88E8-593B14CC9244}.Release|Any CPU.ActiveCfg = Release|Any CPU
  {D413A817-A2A1-4D56-88E8-593B14CC9244}.Release|Any CPU.Build.0 = Release|Any CPU
 EndGlobalSection
EndGlobal
'@
    $solution | Set-Content -LiteralPath (Join-Path $projectDir 'CSharpSmokeTest.sln') -Encoding UTF8
    $build=Invoke-LoggedProcess $msbuild 'CSharpSmokeTest.csproj /restore /p:Configuration=Release /p:RestoreIgnoreFailedSources=true /nologo /verbosity:minimal' 'msbuild' $projectDir
    if ($build.ExitCode -ne 0) { throw "Visual Studio MSBuild C# compilation failed. $($build.Output) $($build.ErrorOutput)" }
    Save-State 'BuildingWithVisualStudio'
    $ideBuild=Invoke-LoggedProcess $devenvCom ('"'+(Join-Path $projectDir 'CSharpSmokeTest.sln')+'" /Build "Release|Any CPU" /Out "'+(Join-Path $RunDirectory 'ide-build.log')+'"') 'devenv' $projectDir
    $state.IdeBuildExitCode=$ideBuild.ExitCode
    if ($ideBuild.ExitCode -ne 0) { throw "Visual Studio IDE command-line build failed. $($ideBuild.Output) $($ideBuild.ErrorOutput)" }
    Save-State 'RunningCSharp'
    $program=Join-Path $projectDir ('bin\Release\'+$framework+'\CSharpSmokeTest.dll')
    $run=Invoke-LoggedProcess $dotnet ('"'+$program+'"') 'csharp-run' $projectDir
    $state.CSharpOutput=([string]$run.Output).Trim()
    if ($run.ExitCode -ne 0 -or $state.CSharpOutput -ne 'CSharp OK: 42') { throw "Unexpected C# execution result: $($run.ExitCode), $($state.CSharpOutput)" }
    $state.Status='SUCCESS'; Save-State 'Complete'
} catch {
    $state.Status='FAILED'; $state.Reason=$_.Exception.Message; Save-State 'Failed'
    exit 1
}
