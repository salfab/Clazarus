# Clazarus

*Claude + Lazarus.* Brings your Claude Code sessions back after a Windows reboot.

> **Windows only.** Clazarus reopens your sessions as tabs with Windows Terminal (`wt.exe`), which
> only exists on Windows. The installer is Windows-specific too (the user `PATH` lives in the
> registry). macOS and Linux are not supported.

You had a handful of `claude` sessions running in terminal tabs, Windows restarted, and they are
gone. Clazarus lists your recent sessions, pre-selects the ones that were running before the
reboot, and reopens the ones you pick as tabs of a single Windows Terminal window, each in its
own folder with `claude --resume` and Remote Control enabled.

It works with the shell you already use:

- **Windows PowerShell, PowerShell 7, cmd and Git Bash**: each session opens in the default shell of
  Windows Terminal, and the tab stays open on that shell when `claude` exits.
- **WSL**: sessions of `claude` running inside a WSL distribution are listed too (as
  `Ubuntu:/home/you/project`) and reopened in their distribution.
- The `clazarus` command runs from PowerShell, cmd, Git Bash and WSL.
- **`claude` in WSL folders**: in PowerShell, `claude` typed in a folder that lives in WSL starts the
  distribution's `claude` there, so the session is recorded, and later resumed, in WSL.

![Clazarus picker in Windows Terminal](docs/screenshot.png)

Under each session is a one-line summary: Claude's last "while you were away" recap, or your last
prompt, in quotes, when there is no recap. Selected sessions get a green `●` and the cursor row is
highlighted. Sessions that are already
running are not choices: they are only named on the `running` line.

## Install

```powershell
irm https://raw.githubusercontent.com/salfab/Clazarus/main/install.ps1 | iex
```

Or from a clone:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

This copies the script to `%LOCALAPPDATA%\Programs\Clazarus`, adds a `clazarus` command there and
puts that folder on your user `PATH`; `-Uninstall` removes it. The command works from PowerShell, cmd,
Git Bash and WSL (a second shim, a shell script named `clazarus`, serves both; WSL sees it through the
Windows `PATH`). Terminals opened before the install need a restart to find the command.

It also copies `claude-wsl.ps1` there and adds one line to your PowerShell profiles (`profile.ps1` of
PowerShell 7 and of Windows PowerShell) that loads it. It defines a `claude` function: in a folder that
lives in WSL, reached as `\\wsl$\<distro>\...`, `\\wsl.localhost\<distro>\...` or through a Windows
symbolic link to such a folder (for example `C:\sources\project` linked to
`\\wsl$\Ubuntu\home\you\project`), it runs `wsl.exe -d <distro> --cd <folder>` and starts the
distribution's `claude` with your arguments. Anywhere else it runs the Windows `claude` unchanged.
`-NoWslClaude` installs without it; `-Uninstall` removes the profile line too. Only PowerShell gets
the function: cmd and Git Bash still run the Windows `claude`.

**Updates are automatic.** On every start, the installed copy compares the commit it was installed
from with the head of `main` on GitHub. When `main` has moved, it downloads the new script and runs
that one, and updates `claude-wsl.ps1` along with it. Offline, it runs the installed version. `clazarus -NoUpdate` skips the check.

## Usage

```powershell
clazarus
```

Without installing: `powershell -ExecutionPolicy Bypass -File .\Restore-ClaudeSessions.ps1`.

| Key | Action |
| --- | --- |
| ↑ / ↓, PgUp / PgDn, Home / End | Move |
| Space | Tick / untick the current session |
| A | Tick all / none |
| Enter | Resurrect only the highlighted session |
| R | Resurrect all the ticked sessions |
| D | Mark the highlighted session for deletion (red `✕`); press again to unmark |
| X | Delete the marked sessions, after a `y/N` confirmation |
| Esc / Q | Quit |

Deleting removes the session's transcript (and its subagent folder) from
`~/.claude/projects`, so it is gone from this machine for good.

Options:

| Option | Default | Meaning |
| --- | --- | --- |
| `-Hours` | `5` | Width of the pre-selected window |
| `-Days` | `30` | Only list sessions active in the last N days |
| `-IncludeDesktop` | off | Also list Claude desktop app sessions (they already stay in the app's sidebar) |
| `-NoWsl` | off | Do not look for sessions inside WSL distributions |
| `-NoCache` | off | Read every transcript again instead of reusing the previous run's results |
| `-ListOnly` | off | Print the list without the interactive picker |
| `-NoUpdate` | off | Skip the update check of the installed copy |

## How it works

- **Sessions** come from the transcripts Claude Code keeps in
  `~/.claude/projects/<project>/<session-id>.jsonl`, which stay there after a session closes. The
  working directory and the title (your `/rename`, else the generated one) are read from them.
- **Pre-selection**: every session whose last activity falls within `-Hours` before a reference
  is pre-selected. When no session is running yet, the reference is the last shutdown, read from
  the registry (`HKLM\SYSTEM\CurrentControlSet\Control\Windows\ShutdownTime`, the same instant
  as the Kernel-General event 13 in the System log). Once some sessions are running again, it is
  the most recent closed session, since you have started reopening them. Pre-selected sessions
  come first in the list, then the others, newest first.
- **Live sessions**: Claude Code keeps a registry of running sessions in `~/.claude/sessions/`.
  Sessions still running are only listed on the `running` line, never offered, and are ignored
  when computing the window, so a session you already reopened never shifts it.
- **Resurrection**: one `wt.exe` call opens every selected session as a tab. Run from Windows
  Terminal, the tabs go into the current window; otherwise into a new one. Without Windows
  Terminal, each session opens in its own PowerShell window.
- **Shell**: each tab starts the default profile of Windows Terminal (read from its
  `settings.json`) and runs `claude` from that shell, so `claude` gets your usual environment and
  the tab stays open on the shell's prompt when `claude` exits. Windows PowerShell, PowerShell 7,
  cmd and Git Bash are supported; for anything else or when the settings cannot be read, Windows
  PowerShell is used. Git Bash is looked up from `git.exe` on the `PATH`.
- **WSL**: a `claude` running inside a WSL distribution keeps its sessions in that distribution's
  home folder, not in your Windows profile. Clazarus reads the `.claude` folder of every user (and
  `root`) of every distribution `wsl -l` lists, except Docker's own, with a single `wsl.exe` call per
  distribution (`find`, `awk`, `grep`), because going through `\\wsl$` costs a round trip per folder
  and per file. It shows them with the distribution in front of the folder (`Ubuntu:/home/you/project`). A WSL session is reopened
  as a tab running `wsl.exe -d <distro> --cd <folder>`, where a bash login shell starts `claude`
  and then leaves you on your shell. The tab takes the look of the Windows Terminal profile named
  after the distribution, which WSL generates, or of the default profile when there is none. Whether
  a WSL session is still running is read from the distribution's `/proc`.
- **Speed**: what is read in each transcript (folder, title, recap) is kept in
  `%LOCALAPPDATA%\Clazarus\cache.json`, and a transcript is read again only when its size or date
  changed. The cache starts over whenever the script is updated, since a new version may read titles
  differently, and it is not used when the version (shown after the logo) is unknown. `-NoCache` ignores
  it. The file can be deleted at any time.
- **Remote Control**: every resurrected session starts with `--remote-control "<title>"`, so it
  shows up under its own name in the Claude app. Whether a session had Remote Control before the
  reboot is not recorded anywhere that survives it, so it is enabled for all of them.

## Requirements

- Windows 10 or 11 (no macOS or Linux support)
- Windows PowerShell 5.1 (built into Windows) or PowerShell 7
- [Claude Code](https://claude.com/claude-code) CLI (`claude`) on the `PATH`
- [Windows Terminal](https://aka.ms/terminal) (optional, for tabs)

## Limitations

- A session left idle for more than `-Hours` before the shutdown is not pre-selected. It is still
  listed; select it by hand.
- Reading WSL sessions starts the distributions that are stopped, which takes a moment; `-NoWsl`
  skips them. The distribution needs GNU `find` (for `-printf`), `awk` and `grep`, as Ubuntu and
  Debian have; a minimal busybox-based one (Alpine) may not, and its sessions are then not listed.
- In WSL, `claude` must be found by a bash login shell (`bash -lic`), which is where the installer
  of Claude Code puts it. If you only set its `PATH` in `.zshrc`, the tab will open without it.
- Sleep and hibernation are not shutdowns: they leave the shutdown time unchanged. That matters
  little, since sleeping does not end the sessions.
- It relies on Claude Code's local file layout, which is not a public API and may change.
