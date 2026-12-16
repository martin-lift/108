#Requires -Version 5.1
$ErrorActionPreference='Stop'
$source=Join-Path (Split-Path -Parent $PSScriptRoot) 'Install-VisualStudio-Worker.ps1'
$tokens=$null; $errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$errors)
if($errors){throw ($errors|Out-String)}
$functionAst=$ast.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-LoggedProcess'},$true)
if(-not $functionAst){throw 'Process helper was not found.'}
# Load the actual process helper without running the worker or any installation.
. ([scriptblock]::Create($functionAst.Extent.Text))
$RunDirectory=Join-Path $env:TEMP ('Cabinet307-ProcessTest-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $RunDirectory|Out-Null
$command=Join-Path $env:SystemRoot 'System32\cmd.exe'
$result=Invoke-LoggedProcess $command '/d /c "echo CSharpTest & echo ExpectedError 1>&2 & exit /b 7"' 'nonzero' $RunDirectory
if($result.ExitCode -ne 7){throw "Expected exit code 7, received '$($result.ExitCode)'."}
if($result.Output.Trim() -ne 'CSharpTest'){throw 'Standard output was not captured.'}
if($result.ErrorOutput.Trim() -ne 'ExpectedError'){throw 'Standard error was not captured.'}
$result=Invoke-LoggedProcess $command '/d /c exit /b 0' 'zero' $RunDirectory
if($result.ExitCode -ne 0){throw "Expected exit code 0, received '$($result.ExitCode)'."}
$powershell=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$result=Invoke-LoggedProcess $powershell '-NoProfile -Command "1..10000 | ForEach-Object { ''buffer-check'' }; [Console]::Error.WriteLine(''stderr-check''); exit 9"' 'buffer' $RunDirectory
if($result.ExitCode -ne 9 -or $result.Output.Length -lt 100000 -or $result.ErrorOutput.Trim() -ne 'stderr-check'){throw 'Large-output process regression.'}
'PASS: native exit codes 0, 7, 9; stdout/stderr; output larger than a pipe buffer.'
