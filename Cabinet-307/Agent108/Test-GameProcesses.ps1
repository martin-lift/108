$ErrorActionPreference='Stop'
. "$PSScriptRoot\GameProcesses.ps1"
function Assert($value,$message){if(-not $value){throw $message}}
$script:Processes=@()
function New-FakeProcess($name,[bool]$fail=$false){
    $p=[pscustomobject]@{ProcessName=$name;Id=12345;Handle=1;HasExited=$false;Kills=0;Fail=$fail;Disposed=$false}
    $p | Add-Member ScriptMethod Kill {if($this.Fail){throw 'simulated access denied'};$this.Kills++;$this.HasExited=$true}
    $p | Add-Member ScriptMethod WaitForExit {param($timeout) $this.HasExited}
    $p | Add-Member ScriptMethod Dispose {$this.Disposed=$true}
    $p
}
function Get-Process {param($ErrorAction) $script:Processes | Where-Object {-not $_.HasExited}}
function Start-Sleep {param($Milliseconds)}
$command=Get-ClassroomGameStopCommand
$script:Processes=@(New-FakeProcess RobloxPlayerBeta;New-FakeProcess RobloxPlayer)
$r=& $command $env:COMPUTERNAME 'OTHER'
Assert ($r.Stopped -eq 2 -and $r.Remaining -eq 0 -and $r.Status -eq 'GAMES_STOPPED') 'Roblox players not stopped'
Assert (@($script:Processes | Where-Object {$_.Kills -ne 1 -or -not $_.Disposed}).Count -eq 0) 'Process lifecycle incorrect'
$script:Processes=@('RobloxStudioBeta','chrome','explorer','Windows10Universal','Teacher108' | ForEach-Object {New-FakeProcess $_})
$r=& $command $env:COMPUTERNAME 'OTHER'
Assert ($r.Stopped -eq 0 -and @($script:Processes | Where-Object Kills -ne 0).Count -eq 0) 'Unlisted process killed'
$script:Processes=@(New-FakeProcess RobloxPlayerBeta $true)
$r=& $command $env:COMPUTERNAME 'OTHER'
Assert ($r.Status -eq 'GAMES_REMAINING' -and $r.Remaining -eq 1 -and $r.Diagnostics -match 'access denied') 'Failure reported as success'
foreach($names in @(@('WRONG','OTHER'),@($env:COMPUTERNAME,$env:COMPUTERNAME),@('','OTHER'))){
    $failed=$false;try{& $command @names | Out-Null}catch{$failed=$true}
    Assert $failed 'Unsafe identity allowed'
}
$script:Processes=@(New-FakeProcess 'prefix-MYGAME-helper';New-FakeProcess 'chrome';New-FakeProcess 'Agent108';New-FakeProcess 'svchost')
$r=& $command $env:COMPUTERNAME 'OTHER' -Patterns @('mygame','Agent','svchost','','ch')
Assert ($r.Stopped -eq 1) 'Literal substring matching or protected processes failed'
$script:Processes=@(New-FakeProcess RobloxPlayerBeta)
$r=& $command $env:COMPUTERNAME 'OTHER' -Patterns @()
Assert ($r.Stopped -eq 0) 'Empty list must not match all processes'
$normalized=@(ConvertTo-GamePatterns @('',' ','ab',' RobloxPlayer ','robloxplayer','RobloxPlayerBeta'))
Assert ($normalized.Count -eq 2 -and $normalized[0] -eq 'RobloxPlayer') 'Normalization failed'
$script:Processes=@(New-FakeProcess 'RobloxPlayerBeta-helper';New-FakeProcess 'MY[GAME]';New-FakeProcess 'MYXGAME')
$r=& $command $env:COMPUTERNAME 'OTHER' -Patterns @('robloxplayer','[game]')
Assert ($r.Stopped -eq 2) 'Fragments must match case-insensitively and literally'
$script:SavedPatterns=$null
function Test-Path { $true }
function Set-ItemProperty { param($LiteralPath,$Name,$Value) $script:SavedPatterns=$Value }
function Encode($text) { -join ([Text.Encoding]::UTF8.GetBytes($text) | ForEach-Object {$_.ToString('x2')}) }
Set-GamePatterns (Encode '["", "xy", " MyGame ", "mygame"]')
Assert ($script:SavedPatterns -eq '["MyGame"]') 'Saved fragments not normalized'
Set-GamePatterns (Encode '[]')
Assert ($script:SavedPatterns -eq '[]') 'Empty list not preserved'
foreach($bad in @('zz',(Encode '{}'),(Encode '[123]'))) {
    $failed=$false;try {Set-GamePatterns $bad}catch{$failed=$true};Assert $failed 'Malformed list accepted'
}
'PASS: configurable literal fragments, defaults, normalization, empty list, protected processes, identity and failure reporting; simulated.'


function Get-ItemProperty { @{GamePatterns='[]'} }
if (@(Read-GamePatterns).Count -ne 0) { throw 'Empty saved list not preserved' }
function Get-ItemProperty { @{GamePatterns='[" xyz ","xy",""]'} }
$values=@(Read-GamePatterns)
if($values.Count -ne 1 -or $values[0] -ne 'xyz'){throw 'Saved list normalization failed'}
function Get-ItemProperty { $null }
if (@(Read-GamePatterns).Count -ne 2) { throw 'Missing list defaults failed' }
'PASS: persisted empty list, normalization and defaults'

# Simulated package API: handles represent correct, wrong, absent and unreadable identities.
Add-Type -TypeDefinition @'
using System;
namespace Agent108 {
    public static class ProcessPackage {
        public static string Read(IntPtr handle) {
            switch(handle.ToInt32()) {
                case 11: return "CleverAppsPteLtd.MergeLagoon_1.519.4.0_x64__gv7qvy9wkjyd0";
                case 12: return "OtherStudio.DifferentGame_1.0.0.0_x64__publisher";
                case 13: return null;
                case 14: throw new UnauthorizedAccessException("simulated package access denied");
                case 15: return "cleverappspteltd.mergelagoon_9.0.0.0_x64__gv7qvy9wkjyd0";
                default: throw new Exception("Unexpected test handle");
            }
        }
    }
}
'@
$pattern='proj.microsoft2 | package-contains=CleverAppsPteLtd.MergeLagoon'
$normalized=@(ConvertTo-GamePatterns @(' proj.microsoft2 | PACKAGE-CONTAINS = CleverAppsPteLtd.MergeLagoon ', $pattern.ToUpperInvariant()))
Assert ($normalized.Count -eq 1 -and $normalized[0] -ceq $pattern) 'Package normalization failed'
foreach($bad in @('abc | folder=game','abc | package-contains=','xy | package-contains=game','abc | package-contains=xy','abc | package-contains=game | extra')) {
    $failed=$false;try {ConvertTo-GamePatterns @($bad) | Out-Null}catch{$failed=$true}
    Assert $failed 'Invalid package condition accepted'
}
$script:Processes=@(foreach($handle in 11..15){$p=New-FakeProcess 'prefix-PROJ.MICROSOFT2-helper';$p.Handle=$handle;$p})
$other=New-FakeProcess 'DifferentGame';$other.Handle=11;$script:Processes+=@($other)
$r=& $command $env:COMPUTERNAME 'OTHER' -Patterns @($pattern)
Assert ($r.Stopped -eq 2) 'Package AND name matching, case or updated package version failed'
Assert ($script:Processes[0].Kills -eq 1 -and $script:Processes[4].Kills -eq 1) 'Correct packages not stopped'
Assert (@($script:Processes | Where-Object { $_.Handle -in 12,13,14 -and $_.Kills -ne 0 }).Count -eq 0) 'Wrong, missing or unreadable package stopped'
Assert ($other.Kills -eq 0) 'Package match bypassed name fragment'
Assert ($r.Diagnostics -match 'package access denied') 'Unreadable package not reported'
$script:Processes=@(New-FakeProcess 'proj.microsoft2');$script:Processes[0].Handle=13
$r=& $command $env:COMPUTERNAME 'OTHER' -Patterns @('proj.microsoft2')
Assert ($r.Stopped -eq 1) 'Legacy name-only rule now requires a package'
Set-GamePatterns (Encode ('["'+$pattern+'"]'))
Assert ($script:SavedPatterns -eq ('["'+$pattern+'"]')) 'Package rule registry round trip failed'
'PASS: package rules: name AND package, literal fragments, case, versions, no/wrong/unreadable package, legacy and persistence'
