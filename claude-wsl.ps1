<#
    Dot-sourced by the PowerShell profile (see install.ps1). Defines a "claude" function, which PowerShell
    picks over claude.exe: typed in a folder that lives in WSL, reached as \\wsl$\<distro>\... or
    \\wsl.localhost\<distro>\... or through a Windows symbolic link to such a folder, it starts the
    distribution's own claude in the matching Linux folder. Anywhere else it runs the Windows claude.exe
    unchanged. A session started inside WSL is recorded there, so Clazarus later resumes it in WSL too.
#>

# The WSL distribution and Linux folder behind a Windows folder, or $null when it is a Windows folder.
# Symbolic links are followed on the folder and on each of its parents.
function Get-ClaudeWslTarget([string]$path) {
    for ($hops = 0; $path -and $hops -lt 32; $hops++) {
        if ($path -match '^(?:\\\\|//)(?:wsl\$|wsl\.localhost)[\\/]([^\\/]+)([\\/].*)?$') {
            $linux = ($Matches[2] -replace '\\', '/').TrimEnd('/')
            return [pscustomobject]@{ Distro = $Matches[1]; Path = $(if ($linux) { $linux } else { '/' }) }
        }
        # The deepest link among the folder and its parents: rewrite the path through it and look again
        $rewritten = $null
        $dir = $path
        while ($dir) {
            $item = Get-Item -LiteralPath $dir -Force -ErrorAction SilentlyContinue
            if ($item -and $item.LinkType -in 'SymbolicLink', 'Junction') {
                $target = @($item.Target)[0]
                if ($target) {
                    # Windows PowerShell 5.1 gives a UNC target as "UNC\server\share\..."
                    $target = $target -replace '^UNC\\', '\\'
                    # A relative target is relative to the link's own folder
                    if (-not [IO.Path]::IsPathRooted($target)) { $target = Join-Path (Split-Path $dir) $target }
                    $rewritten = $target.TrimEnd('\') + $path.Substring($dir.TrimEnd('\').Length)
                }
                break
            }
            $parent = Split-Path $dir
            if (-not $parent -or $parent -eq $dir) { break }
            $dir = $parent
        }
        if (-not $rewritten) { return $null }
        $path = $rewritten
    }
    $null
}

function claude {
    $location = Get-Location
    $target = if ($location.Provider.Name -eq 'FileSystem') { Get-ClaudeWslTarget $location.ProviderPath }
    if ($target) {
        # bash -l -i, as a terminal opens it, so the distribution's PATH finds claude; "$@" keeps every argument
        wsl.exe -d $target.Distro --cd $target.Path --exec bash -lic 'claude "$@"' claude @args
        return
    }
    $exe = Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $exe) { Write-Error 'claude: command not found'; return }
    & $exe.Source @args
}
