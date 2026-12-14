# Literal, case-insensitive fragments; never interpreted as wildcards or code.
function ConvertTo-GamePatterns($Values) {
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($value in @($Values)) {
        if ($value -isnot [string]) { throw 'Process fragments must be strings.' }
        $fragment = $value.Trim()
        if ($fragment.Length -lt 3) { continue }
        if ($fragment.Length -gt 260 -or $fragment.Contains("`n") -or $fragment.Contains("`r")) { throw 'Invalid process fragment.' }
        if ($fragment.Contains('|')) {
            $parts = $fragment.Split('|')
            if ($parts.Count -ne 2 -or $parts[0].Trim().Length -lt 3 -or
                $parts[1] -notmatch '^\s*package-contains\s*=\s*(.+?)\s*$' -or $Matches[1].Trim().Length -lt 3) {
                throw 'Expected: name fragment | package-contains=package fragment (at least 3 characters each).'
            }
            $fragment = $parts[0].Trim() + ' | package-contains=' + $Matches[1].Trim()
        }
        if ($seen.Add($fragment)) { $fragment }
    }
}
function Read-GamePatterns {
    $item = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Agent108' -Name GamePatterns -ErrorAction SilentlyContinue
    if ($null -eq $item -or $null -eq $item.GamePatterns) { return @('RobloxPlayerBeta', 'RobloxPlayer') }
    ConvertTo-GamePatterns ($item.GamePatterns | ConvertFrom-Json)
}
function Set-GamePatterns([string]$Hex) {
    if ($Hex.Length -gt 24000 -or $Hex -notmatch '\A(?:[0-9a-fA-F]{2})+\z') { throw 'Invalid process list encoding.' }
    $bytes = New-Object byte[] ($Hex.Length / 2)
    for ($i=0; $i -lt $bytes.Length; $i++) { $bytes[$i]=[Convert]::ToByte($Hex.Substring($i*2,2),16) }
    $json = [Text.UTF8Encoding]::new($false,$true).GetString($bytes)
    if (-not $json.TrimStart().StartsWith('[')) { throw 'Process list must be a JSON array.' }
    $patterns = @(ConvertTo-GamePatterns ($json | ConvertFrom-Json))
    $key='HKLM:\SOFTWARE\Agent108'
    if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key | Out-Null }
    Set-ItemProperty -LiteralPath $key -Name GamePatterns -Value (ConvertTo-Json -InputObject $patterns -Compress)
}
function Get-ClassroomGameStopCommand {
    $command = {
        param([string]$ExpectedName, [string]$TeacherName, [string[]]$Patterns = @('RobloxPlayerBeta', 'RobloxPlayer'))
        $ErrorActionPreference = 'Stop'
        if ([string]::IsNullOrWhiteSpace($ExpectedName) -or
            $env:COMPUTERNAME -ine $ExpectedName -or $env:COMPUTERNAME -ieq $TeacherName) {
            throw "Unexpected remote identity: $env:COMPUTERNAME (expected $ExpectedName)."
        }
        $rules = @(foreach ($rule in @(ConvertTo-GamePatterns $Patterns)) {
            $parts=$rule.Split('|')
            [pscustomobject]@{Name=$parts[0].Trim(); Package=$(if($parts.Count -eq 2){$parts[1].Substring($parts[1].IndexOf('=')+1).Trim()}else{''})}
        })
        if (@($rules | Where-Object Package).Count -gt 0 -and -not ('Agent108.ProcessPackage' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.ComponentModel;
using System.Runtime.InteropServices;
namespace Agent108 {
    public static class ProcessPackage {
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode, ExactSpelling=true)]
        private static extern int GetPackageFullName(IntPtr process, ref uint length, StringBuilder name);
        public static string Read(IntPtr process) {
            uint length=0;
            int result=GetPackageFullName(process, ref length, null);
            if(result==15700) return null; // APPMODEL_ERROR_NO_PACKAGE
            if(result!=122) throw new Win32Exception(result);
            var name=new StringBuilder((int)length);
            result=GetPackageFullName(process, ref length, name);
            if(result!=0) throw new Win32Exception(result);
            return name.ToString();
        }
    }
}
'@
        }
        $notes = [Collections.Generic.List[string]]::new()
        function Matches-GameProcess($process) {
            if ($process.Id -eq $PID -or $process.Id -le 4 -or $process.ProcessName -in @('Agent108','powershell','pwsh','wininit','winlogon','csrss','lsass','services','svchost','smss','System','Registry')) { return $false }
            $packageRead=$false; $package=''
            foreach ($rule in $rules) {
                if ($process.ProcessName.IndexOf($rule.Name, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
                if (-not $rule.Package) { return $true }
                if (-not $packageRead) {
                    try { $package=[Agent108.ProcessPackage]::Read($process.Handle) }
                    catch { $notes.Add("Package identity unreadable for PID $($process.Id): $($_.Exception.Message)") }
                    $packageRead=$true
                }
                if ($package -and $package.IndexOf($rule.Package,[StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
            }
            return $false
        }
        $before = @(Get-Process -ErrorAction Stop | Where-Object { Matches-GameProcess $_ })
        $stopped = 0
        foreach ($process in $before) {
            try {
                # Hold the OS process handle, so PID reuse cannot target a different app.
                $null = $process.Handle
                if ($process.HasExited) { continue }
                if (-not (Matches-GameProcess $process)) { continue }
                $process.Kill()
                if ($process.WaitForExit(1000)) { $stopped++ }
                else { $notes.Add("Exit not confirmed for $($process.ProcessName), PID $($process.Id).") }
            } catch {
                $notes.Add("PID $($process.Id): $($_.Exception.Message)")
            } finally { $process.Dispose() }
        }
        Start-Sleep -Milliseconds 500
        $remaining = @(Get-Process -ErrorAction Stop | Where-Object { Matches-GameProcess $_ })
        foreach ($process in $remaining) {
            $notes.Add("Remaining: $($process.ProcessName), PID $($process.Id).")
            $process.Dispose()
        }
        [pscustomobject]@{
            Computer = $env:COMPUTERNAME
            Status = $(if ($remaining.Count -eq 0) { 'GAMES_STOPPED' } else { 'GAMES_REMAINING' })
            Stopped = $stopped; Remaining = $remaining.Count; Diagnostics = ($notes -join "`n")
        }
    }
    # Include the parser in the remote command; never interpolate user rules as code.
    $body=$command.ToString()
    [scriptblock]::Create($body.Insert($body.IndexOf('$ErrorActionPreference'), "function ConvertTo-GamePatterns {`n${function:ConvertTo-GamePatterns}`n}`n"))
}
