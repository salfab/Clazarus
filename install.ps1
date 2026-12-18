<#
.SYNOPSIS
    Installs Clazarus as a global "clazarus" command (or removes it with -Uninstall).

.DESCRIPTION
    Copies Restore-ClaudeSessions.ps1 to -InstallDir, writes shims next to it and adds that folder
    to the user PATH. clazarus.cmd serves PowerShell, cmd and Windows Terminal; "clazarus", a shell
    script without extension, serves Git Bash, which does not run .cmd files by bare name.
    It also installs claude-wsl.ps1 and dot-sources it from the PowerShell profiles (PowerShell 7 and
    Windows PowerShell): "claude" typed in a folder that lives in WSL then starts the distribution's
    claude, so the session is recorded, and resumed, in WSL. -NoWslClaude skips that part.
    Run from a clone, it installs the local script; run through "irm ... | iex", it downloads it
    from GitHub. The installed copy then updates itself whenever GitHub's main branch moves.

.EXAMPLE
    .\install.ps1
    .\install.ps1 -NoWslClaude
    .\install.ps1 -Uninstall
    irm https://raw.githubusercontent.com/salfab/Clazarus/main/install.ps1 | iex
#>
param(
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA 'Programs\Clazarus'),
    [switch]$Uninstall,
    # Do not install the "claude" function that starts the WSL claude in WSL folders
    [switch]$NoWslClaude
)

$ErrorActionPreference = 'Stop'
$scriptName = 'Restore-ClaudeSessions.ps1'
$repo       = 'salfab/Clazarus'
$wslClaude  = 'claude-wsl.ps1'
$profileTag = '# Clazarus: claude in WSL folders'
# Profiles of every host, for PowerShell 7 and Windows PowerShell (Documents may be redirected to OneDrive)
$documents = [Environment]::GetFolderPath('MyDocuments')
$profiles  = @((Join-Path $documents 'PowerShell\profile.ps1'), (Join-Path $documents 'WindowsPowerShell\profile.ps1'))

# Removes the line this installer added to each profile, and the file if nothing else is left in it
function Remove-ProfileHook {
    foreach ($p in $profiles | Where-Object { Test-Path -LiteralPath $_ }) {
        $lines = @(Get-Content -LiteralPath $p | Where-Object { $_ -notlike "*$profileTag" })
        if ($lines.Count -eq @(Get-Content -LiteralPath $p).Count) { continue }
        if ($lines | Where-Object { $_.Trim() }) { Set-Content -LiteralPath $p $lines -Encoding UTF8 }
        else { Remove-Item -LiteralPath $p }
    }
}

# Read the raw user PATH so %VARIABLES% stay unexpanded when it is written back
$envKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
$userPath = $envKey.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
$entries = @($userPath -split ';' | Where-Object { $_ })
$normalized = $InstallDir.TrimEnd('\')
$isOnPath = [bool]($entries | Where-Object { $_.TrimEnd('\') -ieq $normalized })

function Set-UserPath([string[]]$newEntries) {
    $envKey.SetValue('Path', ($newEntries -join ';'), [Microsoft.Win32.RegistryValueKind]::ExpandString)
    # Tell running programs (Explorer, Windows Terminal) that the environment changed
    if (-not ('Clazarus.Native' -as [type])) {
        Add-Type -Namespace Clazarus -Name Native -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)]
public static extern System.IntPtr SendMessageTimeout(System.IntPtr hWnd, uint msg, System.UIntPtr wParam,
    string lParam, uint flags, uint timeout, out System.UIntPtr result);
'@
    }
    $result = [UIntPtr]::Zero
    [Clazarus.Native]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result) | Out-Null
}

if ($Uninstall) {
    Remove-ProfileHook
    if (Test-Path $InstallDir) { Remove-Item $InstallDir -Recurse -Force }
    if ($isOnPath) { Set-UserPath @($entries | Where-Object { $_.TrimEnd('\') -ine $normalized }) }
    Write-Host "Clazarus removed from $InstallDir."
    return
}

New-Item -ItemType Directory -Force $InstallDir | Out-Null
$target = Join-Path $InstallDir $scriptName
$local = if ($PSScriptRoot) { Join-Path $PSScriptRoot $scriptName }
if ($local -and (Test-Path $local)) {
    Copy-Item $local $target -Force
    Copy-Item (Join-Path $PSScriptRoot $wslClaude) (Join-Path $InstallDir $wslClaude) -Force
    # The clone's commit; without git, "local" makes the first run update from GitHub
    $version = try { git -C $PSScriptRoot rev-parse HEAD 2>$null } catch { $null }
    if (-not $version) { $version = 'local' }
} else {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $version = (Invoke-RestMethod "https://api.github.com/repos/$repo/commits/main" -UseBasicParsing).sha
    Invoke-WebRequest "https://raw.githubusercontent.com/$repo/$version/$scriptName" -OutFile $target -UseBasicParsing
    Invoke-WebRequest "https://raw.githubusercontent.com/$repo/$version/$wslClaude" -OutFile (Join-Path $InstallDir $wslClaude) -UseBasicParsing
}
# The installed copy compares this with GitHub's main on every start and updates itself
Set-Content (Join-Path $InstallDir 'version') $version -Encoding ASCII

# Shim: forwards every argument, e.g. "clazarus -Hours 3"
Set-Content (Join-Path $InstallDir 'clazarus.cmd') -Encoding ASCII -Value @"
@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0$scriptName" %*
"@

# Shim for Git Bash and WSL: no extension, LF line endings, no BOM. powershell.exe needs a Windows path, which
# cygpath (Git Bash) or wslpath (WSL, where the Windows PATH is visible) provides.
$bashShim = @'
#!/bin/sh
dir=$(dirname "$0")
if command -v cygpath >/dev/null 2>&1; then dir=$(cygpath -w "$dir"); else dir=$(wslpath -w "$dir"); fi
exec powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$dir/__SCRIPT__" "$@"
'@
$bashShim = ($bashShim -replace "`r`n", "`n").Replace('__SCRIPT__', $scriptName) + "`n"
[IO.File]::WriteAllText((Join-Path $InstallDir 'clazarus'), $bashShim, (New-Object Text.UTF8Encoding $false))

# The "claude" function for WSL folders: one tagged line per profile, guarded so that a profile synced to a
# machine without Clazarus (OneDrive) does not fail
Remove-ProfileHook
if (-not $NoWslClaude) {
    $hookPath = Join-Path $InstallDir $wslClaude
    $hook = "if (Test-Path '$hookPath') { . '$hookPath' } $profileTag"
    foreach ($p in $profiles) {
        New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null
        Add-Content -LiteralPath $p $hook -Encoding UTF8
    }
}

if (-not $isOnPath) { Set-UserPath ($entries + $InstallDir) }
# The current shell does not reread PATH from the registry
if (-not (($env:Path -split ';') | Where-Object { $_.TrimEnd('\') -ieq $normalized })) {
    $env:Path = "$env:Path;$InstallDir"
}

Write-Host "Clazarus installed in $InstallDir. Run: clazarus"
if (-not $NoWslClaude) { Write-Host 'PowerShell windows opened before this install need a restart for "claude" to start the WSL claude in WSL folders.' }
if (-not $isOnPath) { Write-Host 'Terminals opened before this install need a restart to find it.' }
