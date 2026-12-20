# dotfiles-windows

PowerShell dotfiles for Windows, and bash dotfiles for its WSL distribution, managed by the separate `homeskillet` CLI.
This repository holds the configuration, its setup steps and helpers, and checks; the manager's Go source lives in the
`homeskillet` repository.

> **Requires** [homeskillet](https://github.com/nicholashoule/homeskillet)
> 0.2.0 or later; 0.3.0 adds `homeskillet update`, and 0.4.0
> `homeskillet prepare`, which the install steps run. Each passes the checks
> on Windows 11.

## What's Included

- **Shell:** a PowerShell 7 profile in `~\.config\powershell`, outside the Documents folder OneDrive may redirect,
  loaded by a one-line stub where PowerShell looks. It sets environment defaults and PATH, then loads one snippet per
  tool from `~\.config\powershell\profile.d`: PSReadLine, aliases, functions, .NET, GitHub, Go, GnuPG, homeskillet,
  OpenSSH, and the prompt. Telemetry is off wherever a tool allows it, and every snippet stays silent when its tool is
  missing.
- **Prompt:** Oh My Posh themes, identical to those in `dotfiles-linux` and `dotfiles-macos`, with the date and time at
  the left; `bubblesextra` by default.
- **Terminal:** a Windows Terminal fragment that starts PowerShell without its banner, in the Nerd Font the setup steps
  install.
- **Tools:** `packages.psd1`, the winget packages for this machine, installed by a setup step and upgraded by
  `install-packages.ps1`.
- **WSL:** `home/wsl/`, the home of the WSL distribution: bash with one snippet per tool, the same Oh My Posh prompt,
  Git defaults, tmux, and vim, taken from `dotfiles-linux` where they work in WSL, and setup steps that install apt
  packages such as `jq` and `ripgrep`, Oh My Posh, a .NET SDK, and Go there (see [WSL](#wsl)).
- **Helpers and setup steps:** the profile stub, a commented `local.ps1` for this machine's overrides, Scoop's
  configuration, the winget packages, VS Code's extensions and settings, the Meslo Nerd Font, and per-user .NET SDK and
  Go toolchains; and for a new machine, Developer Mode and WSL.
- **Safety:** a pre-commit hook, CI, and `.gitignore` rules that keep secrets and personal details out of this public
  repository, plus regression checks.

## Install

On a new machine, in Windows PowerShell, in this order:

1. **homeskillet**, which also gets the machine ready. From a folder of your own, such as Downloads, paste the commands
   under [Installing](https://github.com/nicholashoule/homeskillet/blob/main/docs/windows.md#installing) in
   homeskillet's Windows guide. They download its latest release and, only if it matches the release's `SHA256SUMS`, run
   its `prepare`, then its `install`. `prepare` offers what is missing, each fix shown and run only once you answer `y`:
   Settings, for you to turn on Developer Mode, which links need; winget, when it is missing; and Git and PowerShell 7,
   through winget. `install` runs once `prepare` reports `ready`. On Windows 11 with all of these in place, the commands
   reported `ready` and changed nothing; the offers on a new machine are not yet verified here.

   Then delete the two downloaded files and open a new terminal. If homeskillet says `~\.local\bin` is not on your Path,
   add it to your user Path first. Later, `homeskillet update` installs new releases.

2. **The clone**. Use your fork's URL if you have one (see [Customize](#customize)), and keep the clone under your
   profile directory and outside OneDrive, since the links point into it. The last line turns on the pre-commit hook,
   which keeps secrets out of your commits:

   ```powershell
   git clone https://github.com/OWNER/dotfiles-windows.git $HOME\projects\dotfiles-windows
   Set-Location $HOME\projects\dotfiles-windows
   git config core.hooksPath .githooks
   ```

3. **Link and set up**, from the clone:

   ```powershell
   homeskillet check .   # report any problem in the manifests or files
   homeskillet link .    # link every file under home/
   homeskillet setup .   # review the setup steps and run the ones you approve
   ```

   Setup installs PowerShell 7 first, unless `prepare` did, then the tools, font, and toolchains, and creates the
   profile stub (see [Setup Steps](#setup-steps)). Then open a new PowerShell 7 terminal, which loads the profile.

4. **WSL**, optionally, in PowerShell 7, from the clone (see [WSL](#wsl)):

   ```powershell
   enable-wsl.ps1             # turn on WSL and install Ubuntu; restart if it asks
   wsl                        # once, to create your Linux user; then exit
   homeskillet wsl install    # homeskillet's Linux build in the distribution
   homeskillet wsl link .     # link home/wsl/ into its home
   homeskillet wsl setup .    # review the wsl- steps and run the ones you approve
   ```

Without homeskillet, install Git with `winget install --id Git.Git --exact --source winget`, clone as above, and link or
copy the files by hand: each file under `home/` belongs at the same path under your profile directory (`%USERPROFILE%`),
and links need Developer Mode (Settings, System, For developers). The setup steps in [bootstrap.json](bootstrap.json),
then [dotfiles.json](dotfiles.json), run as written, from the clone, in PowerShell 7.

### Documents and OneDrive

PowerShell reads your profile only from `Documents\PowerShell` (`$PROFILE.CurrentUserAllHosts` shows the exact path),
and when OneDrive backs up Documents, Windows redirects that folder into OneDrive. So nothing under `home/` goes in
Documents: the profile lives in `~\.config\powershell`, and the `profile` setup step writes a stub where PowerShell
looks, wherever Documents is, that loads it. The stub is a created file, not a link, and loads nothing on a machine
without these dotfiles, such as another PC OneDrive copies it to.

The stub works whether or not OneDrive redirects Documents. To keep Documents out of OneDrive altogether, including the
modules PowerShell installs for you there, turn off its backup in OneDrive's settings (Sync and backup, Manage back up).
Files OneDrive already backed up stay in the OneDrive folder; move back what you need, then run the `profile` step again
for the new Documents.

### The Host Profile

PowerShell runs the stub, and with it this repository's profile, in every host before the host's own profile, `$PROFILE`
(`Microsoft.PowerShell_profile.ps1` in the console). `$PROFILE` stays a local file that nothing here links: installers
write to it, and Coreutils for Windows updates its block there by replacing the whole file, which would turn a link into
a copy.

When moving from an existing profile, anything `$PROFILE` still does that this repository now does runs twice. Remove
those parts from `$PROFILE`, keep only what installers manage there, such as the block between the `DO NOT MODIFY --
coreutils` markers, and move your own settings to `local.ps1`. An existing `profile.ps1` in Documents is left alone:
move what you need from it to `local.ps1`, then run `init-profile.ps1 -Force`, which backs it up first.

## Setup Steps

The setup steps live in two manifests, which homeskillet merges, both declaring `"platforms": ["windows"]` for every
file and step: [bootstrap.json](bootstrap.json) installs the tools, and [dotfiles.json](dotfiles.json) creates the files
that tools write into, beside the links. Neither lists files, so every file under `home/` is linked, but `home/wsl/`,
which is for WSL. homeskillet offers `bootstrap.json`'s steps first, in order:

| Step | Manifest | Runs | Done when |
| --- | --- | --- | --- |
| `powershell` | `bootstrap.json` | `winget install` for PowerShell 7 | `pwsh` is on PATH |
| `packages` | `bootstrap.json` | `install-packages.ps1 -NoUpgrade` on the clone's `packages.psd1`: installs what is missing | it has succeeded with the list and helper as they are |
| `vscode` | `bootstrap.json` | `install-vscode.ps1`: VS Code with winget, unless it is here, then the missing standard extensions from the clone's `extensions.txt` list | it has succeeded with the list and helper as they are |
| `vscode-ai` | `bootstrap.json` | the same helper, for AI assistants, from the clone's `extensions-ai.txt` list; decline it to go without | it has succeeded with the list and helper as they are |
| `vscode-additional` | `bootstrap.json` | the same helper, for other languages and tools, from the clone's `extensions-additional.txt` list; decline it for the standard ones alone | it has succeeded with the list and helper as they are |
| `vscode-devtools` | `bootstrap.json` | the same helper, to debug in Firefox and use Edge's developer tools, from the clone's `extensions-devtools.txt` list; VS Code debugs Chrome and Edge without it | it has succeeded with the list and helper as they are |
| `vscode-replaced` | `bootstrap.json` | the same helper, removing the extensions our lists replace, such as Black's and Flake8's by Ruff, from the clone's `extensions-replaced.txt` list; decline it to keep them | it has succeeded with the list and helper as they are |
| `vscode-settings` | `bootstrap.json` | `init-vscode.ps1`: no extension recommendations, no telemetry, and Ctrl+C and Ctrl+V in the terminal | it has succeeded with the helper as it is |
| `oh-my-posh` | `bootstrap.json` | `winget install` for Oh My Posh | `oh-my-posh` is on PATH |
| `meslo-nerd-font` | `bootstrap.json` | `install-font.ps1`: the Meslo Nerd Font from its latest release, checked against its SHA-256 | MesloLGM Nerd Font is in your per-user fonts folder |
| `dotnet-sdk` | `bootstrap.json` | `install-dotnet.ps1`: the latest LTS .NET SDK into `~\.dotnet` | `~\.dotnet\dotnet.exe` exists |
| `go` | `bootstrap.json` | `install-go.ps1`: the newest patch of the Go release one behind the latest into `~\.local\share\go` | `go` is on PATH |
| `python` | `bootstrap.json` | `uv python install --default`: uv's newest Python, with `python` and `python3` in `~\.local\bin`; uv calls `--default` experimental | `~\.local\bin\python.exe` exists |
| `profile` | `dotfiles.json` | `init-profile.ps1` | `{documents}\PowerShell\profile.ps1` exists, in Documents wherever it is |
| `local` | `dotfiles.json` | `init-local.ps1` | `~\.config\powershell\profile.d\local.ps1` exists |
| `scoop-config` | `dotfiles.json` | `init-scoop-config.ps1` | `~\.config\scoop\config.json` exists |

The steps named `wsl-` are for WSL instead, with `"platforms": ["linux"]` of their own: `homeskillet setup` on Windows
skips them, and `homeskillet wsl setup .` offers them in the distribution (see [WSL](#wsl)).

PowerShell 7 comes first because the helpers run in it, through `pwsh -NoProfile -File`, which its default execution
policy allows for local scripts. winget saves the PATH entries it adds, which only new processes read, so before each
step homeskillet adds them to the step's PATH: a step can run what an earlier step installed in the same run, such as
`pwsh` right after the `powershell` step. That first run on a new machine is not yet verified here; if a step cannot
find a program, open a new terminal and run setup again. `homeskillet setup . --dry-run` lists every step and whether it
is done.

The `profile` step's done check, `{documents}/PowerShell/profile.ps1`, names Documents wherever OneDrive moves it:
homeskillet resolves `{documents}` through Windows' known folders, and to `Documents` under the home given with
`--home`. On Windows 11 with Documents in OneDrive, `homeskillet setup . --dry-run` found the stub there and reported
the step done. The `go` step is done when any `go` is on PATH, such as one from Go's own installer; run `install-go.ps1`
yourself to add the per-user toolchain anyway.

The `packages` step only installs what is missing, so rerunning setup never upgrades a package in use, which some
installers, such as Git's, refuse to do. Upgrade on purpose with `install-packages.ps1`, which upgrades by default, or
one package with commands such as `update-pwsh` and `update-omp`. The profile defines those, so they work in PowerShell
7 and not in Windows PowerShell 5.1 or its ISE.

The steps that install from a list name the list and its helper as `inputs`: homeskillet records them when the step
succeeds and counts the step done until one of them changes, so adding to the list offers the step again. After
uninstalling a listed package by hand, name the step to run it anyway: `homeskillet setup . packages`. homeskillet keeps
that record in its data directory, so with a new data directory the step is offered again.

## Helpers

Helper commands live in [home/.local/share/helpers/pwsh/](home/.local/share/helpers/pwsh/) and are linked into
`~\.local\share\helpers\pwsh`, which the profile adds to the end of PATH so a helper never shadows another command. The
setup steps run them from the repository; afterward they are ordinary commands. Each takes `-Help`, and `-DryRun`, which
only reports:

| Helper | Does |
| --- | --- |
| [init-local.ps1](home/.local/share/helpers/pwsh/init-local.ps1) | Creates `~\.config\powershell\profile.d\local.ps1`, holding only commented examples, unless one exists; `-Force` renames an existing one to a timestamped backup and replaces it |
| [init-profile.ps1](home/.local/share/helpers/pwsh/init-profile.ps1) | Creates the stub PowerShell runs as your profile, at `$PROFILE.CurrentUserAllHosts` or `-Path FILE`, wherever Documents is, unless one exists; `-Force` as above |
| [init-scoop-config.ps1](home/.local/share/helpers/pwsh/init-scoop-config.ps1) | Creates Scoop's `config.json`, in `%XDG_CONFIG_HOME%\scoop` when that is set, unless one exists: the Scoop-Core fork's `master` as its source, and lessmsi for MSI packages; `-Force` as above |
| [install-vscode.ps1](home/.local/share/helpers/pwsh/install-vscode.ps1) | Installs VS Code with winget, unless it is here, then the extensions `~\.config\vscode\extensions.txt` (or `-Path FILE`) lists that are missing; `-NoExtensions` installs VS Code alone; `-Remove` uninstalls those `extensions-replaced.txt` names |
| [init-vscode.ps1](home/.local/share/helpers/pwsh/init-vscode.ps1) | Hides extension recommendations, turns telemetry off, makes Ctrl+C copy and Ctrl+V paste in the terminal, stops the Python extension from asking to relaunch it, and marks column 120, for VS Code, Insiders, VSCodium, and their profiles; keeps what you set yourself and a backup |
| [install-packages.ps1](home/.local/share/helpers/pwsh/install-packages.ps1) | Installs the winget packages `~\.config\winget\packages.psd1` (or `-Path FILE`) lists that are missing and upgrades the rest, with a line for each; `-NoUpgrade` leaves installed ones alone |
| [install-font.ps1](home/.local/share/helpers/pwsh/install-font.ps1) | Installs the Meslo Nerd Font, font files with `-Path FILE`, or a package from winget's font source with `-Id PACKAGE`, for this user and without administrator rights; needs no Oh My Posh |
| [install-dotnet.ps1](home/.local/share/helpers/pwsh/install-dotnet.ps1) | Installs a .NET SDK with Microsoft's `dotnet-install.ps1`, once its signature and the download's SHA-512 check out: the latest LTS, or the release or version you name, into `~\.dotnet` (or `DOTNET_INSTALL_DIR`) |
| [install-go.ps1](home/.local/share/helpers/pwsh/install-go.ps1) | Installs Go from go.dev into `~\.local\share\go` (or `GO_INSTALL_DIR`), after checking its SHA-256: the newest patch of the release one behind the latest, the latest with `-Latest`, or a version (`install-go.ps1 1.26.10`); rerun it to move to a newer patch. A newer toolchain stays unless you name a version |
| [enable-developer-mode.ps1](home/.local/share/helpers/pwsh/enable-developer-mode.ps1) | Turns on Windows' Developer Mode, which lets you create links without administrator rights; Windows asks you to approve that one change |
| [enable-wsl.ps1](home/.local/share/helpers/pwsh/enable-wsl.ps1) | Turns on WSL, after the Windows prompt, and installs Ubuntu, another `-Distribution NAME`, or none with `-NoDistribution`; run `wsl` afterward to create its user |

`install-dotnet.ps1` takes the same shorthands as on Linux and macOS (`LTS`, `STS`, `10.0`, `10.0.1xx`, or `10.0.100`)
and passes other options through, such as `-Runtime aspnetcore`. When a server answers a download with an error, the
installers ask up to three more times, two seconds apart, and then stop. A package whose installer cannot upgrade it,
such as MSYS2, which updates itself (`pacman -Syu`), counts as done.

No setup step runs the two `enable-` helpers: Developer Mode must be on before homeskillet can link anything, and
turning on WSL can need a restart, after which you run `enable-wsl.ps1` again. Neither installer changes your saved
PATH; `dotnet.ps1` and `golang.ps1` put their toolchains first on PATH in PowerShell. Not yet verified on Windows: the
restart path, and the two toolchains' download and install.

## Layout

```text
home/                                   linked into %USERPROFILE%, file by file
  .config/powershell/profile.ps1        the profile: environment, PATH, snippets
  .config/powershell/profile.d/         one snippet per tool
  .config/winget/packages.psd1          the winget packages
  AppData/Roaming/ruff/ruff.toml        Ruff's line length, 120, for Python files in no project
  .config/vscode/extensions*.txt        the VS Code extension lists (see Setup Steps)
  .config/oh-my-posh/themes/            Oh My Posh themes
  .local/share/helpers/pwsh/            helpers, which setup steps run
  AppData/Local/Microsoft/Windows Terminal/Fragments/
                                        the Windows Terminal fragment
  wsl/                                  linked into the WSL home instead, never on Windows
    .bashrc, .bash_profile, .bashrc.d/  bash, with one snippet per tool
    .config/dotfiles/packages.txt       the packages for the distribution
    .config/oh-my-posh/themes/          the same Oh My Posh themes
    .local/share/helpers/sh/            bash helpers, which WSL's setup steps run
bootstrap.json                          platforms and the setup steps that install tools
dotfiles.json                           platforms and the setup steps that create files
scripts/                                repository tooling: checks, lint settings, secret scan
tests/check.sh                          regression checks
```

homeskillet links every file under `home/`, skipping `.DS_Store`, `Thumbs.db`, `desktop.ini`, and `.git`. Names must be
ones Windows can create: no device names such as `CON` or `nul.txt`, no names ending in a dot or space, none of
`<>:"|?*\`, and no two paths that differ only in case. homeskillet checks these rules on any system.

## The Profile

[profile.ps1](home/.config/powershell/profile.ps1) runs in every PowerShell 7 host, loaded by the stub in Documents, in
this order:

1. **Environment:** `POWERSHELL_UPDATECHECK=Off`, `POWERSHELL_TELEMETRY_OPTOUT=1`, and `DO_NOT_TRACK=1`, each unless
   already set. pwsh reads its own two as it starts, so from the profile they reach only the processes a session starts;
   set them as user environment variables to cover every session.
2. **PATH:** the machine and user PATH entries the session lacks are appended, so a terminal opened before a tool was
   installed still finds it; inherited entries keep their order. Then `~\.local\bin`, where homeskillet and other
   installers put commands, and the helpers directory are appended.
3. **Snippets:** every `*.ps1` in `~\.config\powershell\profile.d`, in alphabetical order, including the unmanaged
   `local.ps1`.

### Snippets

| File | What it does |
| --- | --- |
| `00-completion.ps1` | `Register-LazyCompletion`, for the other snippets and `local.ps1`: completes a tool with the script it writes itself, loaded on the first Tab |
| `00-psreadline.ps1` | In interactive consoles: Windows key bindings, history saved as each command runs, predictions from history and plugins as a list (inline in windows smaller than 50 columns by 5 rows), a menu of every completion on Tab, and syntax colors. It runs first because setting the edit mode resets key bindings that later files add. |
| `aliases.ps1` | `ls [-a] [PATH]`, `la`, `ll`, and `env` as on Unix (`-a`, `-la`, or `-al` includes hidden items; `-l` is accepted), and `gs` and `gitcm` for `git status` and `git commit` |
| `functions.ps1` | `hist PATTERN` searches this session's history by regular expression, `edit-last` opens the last command in VS Code, `cdl [PATH]` changes to a directory, or to the home directory, and lists it, `cddl` goes to Downloads, wherever Windows has it, `reload` runs the profile again in this session (see [Reload](#reload)), `Update-WingetPackage ID` upgrades one winget package by its exact ID, `pwsh-version` (`Get-PowerShellVersion`) prints the PowerShell version that is running and its folder, and `update-pwsh [minor\|major]` (`Update-PowerShell`) upgrades the PowerShell 7 that is running: `minor`, the default, within its release line, such as 7.6, saying when a newer line is out, and `major` to the newest |
| `docker.ps1`, `kubectl.ps1` | Their completion, loaded on the first Tab |
| `dotnet.ps1` | `DOTNET_CLI_TELEMETRY_OPTOUT=1` and `DOTNET_NOLOGO=1` unless set; a `~\.dotnet` (or `DOTNET_INSTALL_DIR`) SDK from `install-dotnet.ps1` first on PATH, with `DOTNET_ROOT`, and its global tools appended; in interactive sessions, `dotnet` completion on Tab |
| `git.ps1` | Completion for commands, aliases, long options, branches, and tags, which Git for Windows has only in its own bash |
| `github.ps1` | `set-gh-token` (`Set-GitHubToken`) saves a GitHub token as `GITHUB_TOKEN`; see [GitHub Token](#github-token); `gh` completion, loaded on the first Tab |
| `golang.ps1` | A toolchain from `install-go.ps1` first on PATH; `GOBIN`, or the first `GOPATH` entry's `bin`, appended, read from the environment or the file `go env -w` writes without starting Go; Go's telemetry turned off with `go telemetry off`, which Go saves; completion for `go` and its subcommands |
| `gnupg.ps1` | `new-gpg-key` and `gpg-key-1y`, `-5y`, `-10y` create an Ed25519 signing key for Git's author identity variables; `gpg-keyid` and `gpg-keyid-short` list secret key IDs; `gpg-pub` and `gpg-pub-copy` print or copy public keys; `git-sign-key` makes Git sign commits, globally or with `-Local`, and takes `gpg-keyid` output from the pipeline |
| `homeskillet.ps1` | In interactive sessions on PowerShell 7.3 or later: homeskillet's Tab completion, which it writes itself (`homeskillet completion pwsh`), so it matches the installed version; the first Tab loads it |
| `oh-my-posh.ps1` | In interactive sessions: the Oh My Posh prompt, when it is installed, with the theme named by `OHMYPOSH_THEME` (`bubblesextra` by default): the date and time on the left with a 12-hour clock (`Sun Oct 25 03:51:28 AM UTC 2026`), and the path, Git, language versions, and battery on the right, on a line of their own when the terminal is too narrow for both. Slow parts, such as Git, fill in after `POSH_STREAMING` milliseconds (100 unless set, 0 for off). `update-omp` (`Update-OhMyPosh`) upgrades Oh My Posh with winget; open a new terminal afterward |
| `opentofu.ps1`, `winget.ps1` | Their completion, which each tool answers itself |
| `python.ps1` | Python is uv's: in interactive sessions, `uv` and `uvx` completion, which the first Tab after each loads; `update-uv` upgrades the `uv` that runs, with winget or uv's own updater, whichever installed it |
| `ssh.ps1` | `Add-SshKey [PATH]` adds keys to the OpenSSH agent unless it already holds one |
| `local.ps1` | Your machine's own settings, created by the `local` step and never linked |

When Coreutils for Windows' integration is in `$PROFILE`, lines typed at the prompt run its `ls`, `la`, `env`, and other
GNU commands instead; scripts still get the functions above. `gp` and `gl` stay PowerShell's aliases for
`Get-ItemProperty` and `Get-Location`, which win over any function of that name.

`Add-SshKey` needs Windows' OpenSSH agent service, and Git for Windows needs pointing at Windows' OpenSSH to use it. Run
both once, the first from an elevated shell:

```powershell
Set-Service ssh-agent -StartupType Automatic; Start-Service ssh-agent
git config --global core.sshCommand C:/Windows/System32/OpenSSH/ssh.exe
```

### Reload

`reload`, typed at the prompt, runs `~\.config\powershell\profile.ps1` again in the session you are in, so an edited or
newly linked snippet takes effect without opening another terminal. It adds no PATH entry twice, and replaces the Oh My
Posh prompt with one for the current `OHMYPOSH_THEME`, or with PowerShell's own when that is `none`. In VS Code's
terminal, the new prompt goes inside VS Code's shell integration, which keeps marking where each command starts and
ends.

Key bindings that `$PROFILE` or you added stay, except on Tab, which opens the completion menu again, and except when
`local.ps1` sets another edit mode, which resets them all.

What an edit removes, such as a function or a PATH entry, stays until a new terminal, and so do values the profile set,
since its defaults yield to values already set. The host's own `$PROFILE` does not run again. `local.ps1` does, so keep
what it adds safe to run twice, as its PATH example is.

### GitHub Token

Builds that download dependencies from private GitHub repositories, such as a Makefile, read `GITHUB_TOKEN`, a personal
access token with access to those repositories. `set-gh-token` asks for it without echoing it and saves it in your user
environment variables, for this session and every program started afterward; terminals already open keep their old value
until restarted. An empty answer changes nothing, and `Set-GitHubToken -Remove` deletes it. Run it again to replace the
token.

Windows keeps user environment variables unencrypted in the registry and passes them to every program you start, so give
the token only the access the builds need, such as a fine-grained token with read-only contents access to those
repositories. Keep it out of `local.ps1`, which is a plain file, and never set it to `''` there: that removes it from
every session. The GitHub CLI reads `GITHUB_TOKEN` ahead of the login `gh auth login` stores, so while it is set, gh
acts with the token's access (see `gh help environment`).

## Windows Terminal

[powershell.json](<home/AppData/Local/Microsoft/Windows Terminal/Fragments/dotfiles-windows/powershell.json>) is a [JSON
fragment extension](https://learn.microsoft.com/windows/terminal/json-fragment-extensions). It updates the PowerShell
profile Windows Terminal generates for PowerShell 7, named by its GUID, to run `pwsh.exe -NoLogo` in `MesloLGM Nerd
Font`. It leaves `settings.json`, which Windows Terminal rewrites itself, alone, and changes you make in Windows
Terminal's settings apply over it. Windows Terminal reads fragments when it starts; remove the file to undo it. A
fragment cannot choose the default profile, so set that in Windows Terminal's startup settings. Not yet verified on
Windows.

## WSL

`home/wsl/` is the home of your WSL distribution. homeskillet links it there, from inside the distribution, and never on
Windows; it never links across the Windows and WSL boundary. From the clone, on Windows:

```powershell
homeskillet wsl install       # homeskillet's Linux build in the distribution, once per version
homeskillet wsl link .        # link home/wsl/ into the distribution's home
homeskillet wsl setup .       # offer the wsl- setup steps there
homeskillet wsl status .      # what is linked, and whether the copy is current
```

Each acts in WSL's default distribution, or the one `--distribution NAME` names. The others run homeskillet's Linux
build there, which must be the version that runs on Windows, so run `homeskillet wsl install` again after `homeskillet
update`. homeskillet copies the clone into the distribution, under `~/.local/share/homeskillet/mirrors/`, and links from
the copy, since WSL shows files on a Windows drive as writable by everyone; edit the clone on Windows and run
`homeskillet wsl link .` again to bring changes across. Ubuntu comes with its own `~/.bashrc` and `~/.bash_logout`,
which the first link reports as conflicts and leaves alone; `homeskillet wsl link . --force` moves them into
homeskillet's `backups/` first. Then open a new WSL shell.

In an open WSL shell, `reload` applies later changes: it replaces the shell with a new one, and refuses while the shell
has jobs. In VS Code's terminal, its shell integration is then off until you open a new one. `cdl DIRECTORY` changes to
a directory and lists it, and `cddl` and `cdt` go to Downloads and Desktop in the Linux home, when they are there.

Once the `wsl-packages` step has installed fzf, a new shell has its keys: Ctrl+R searches the history, Ctrl+T inserts
files at the cursor, Alt+C changes to a directory below this one, and `**` then Tab completes from a list, as in
`vim **`. Esc leaves a list. `dotfiles-linux` says more under
[Search with fzf](https://github.com/nicholashoule/dotfiles-linux#search-with-fzf).

What `home/wsl/` holds is taken from `dotfiles-linux`, byte for byte, where it works in WSL; the checks compare each
copy when that repository is cloned beside this one:

- **Shell:** `.bashrc`, `.bash_logout`, and snippets in `~/.bashrc.d` for aliases, functions, history, fzf's search
  keys, the Oh My Posh prompt, Go, .NET, Python with uv, homeskillet, AWS, Google Cloud, kubectl, OpenTofu, and
  Terraform, each silent when its tool is missing. `00-windows-path.sh` and `zz-windows-path.sh`, this repository's own,
  set Windows' PATH aside while the others load, since searching it is slow, so `local.sh` sees Linux's commands only.
  `.bash_profile` is this repository's own too: `dotfiles-linux`'s without its Ptyxis and GNOME Terminal settings, since
  Windows Terminal draws WSL's text, in the Nerd Font the Windows side installs.
- **Tools:** Git's defaults in `~/.config/git/config`, tmux, vim, `.inputrc`, `.curlrc`, `.hushlogin`, and the same Oh
  My Posh themes as Windows. `.hushlogin` also stops Ubuntu's once-a-day welcome message, which
  `/etc/profile.d/update-motd.sh` shows and records in `~/.motd_shown`; that stamp is Ubuntu's, not this repository's,
  and can be deleted.
- **Helpers** in `~/.local/share/helpers/sh`, as `dotfiles-linux` documents them.

Left out are `dotfiles-linux`'s VS Code helpers and extension lists, since WSL uses Windows' VS Code through its WSL
extension. No step installs a font: Windows Terminal and VS Code draw WSL's text in Windows' fonts. For Linux programs
with windows of their own, which use Linux's, run `install-font.sh` in WSL.

The WSL steps:

| Step | Manifest | Runs | Done when |
| --- | --- | --- | --- |
| `wsl-packages` | `bootstrap.json` | `install-packages.sh`: the missing packages from `~/.config/dotfiles/packages.txt`, with `sudo` | it has succeeded with the list and helper as they are |
| `wsl-oh-my-posh` | `bootstrap.json` | `install-oh-my-posh.sh`: Oh My Posh's latest release, checked against its checksums, into `~/.local/bin` | `oh-my-posh` is on PATH |
| `wsl-dotnet-sdk` | `bootstrap.json` | `install-dotnet.sh`: the latest LTS .NET SDK into `~/.dotnet` | `~/.dotnet/dotnet` exists |
| `wsl-go` | `bootstrap.json` | `install-go.sh`: the newest patch of the Go release one behind the latest into `~/.local/share/go` | `~/.local/share/go/bin/go` exists, so an older `go` from apt does not count |
| `wsl-uv` | `bootstrap.json` | `install-uv.sh`: the latest release's `uv` and `uvx`, checked against their SHA-256, into `~/.local/bin` | `~/.local/bin/uv` exists |
| `wsl-gitconfig` | `dotfiles.json` | `init-gitconfig.sh`: a starter `~/.gitconfig` for identity, signing, and credentials | `~/.gitconfig` exists |
| `wsl-local` | `dotfiles.json` | `init-local.sh`: a commented `~/.bashrc.d/local.sh` for this distribution's settings | `~/.bashrc.d/local.sh` exists |

`sudo` asks for your Linux password only at a terminal, so run `homeskillet wsl setup .` without `--yes`; unattended,
`install-packages.sh` says what it needs and fails rather than wait. `homeskillet wsl link` and `setup` ran in Ubuntu
24.04 under WSL 2: every file linked, the shells loaded silently, and the Oh My Posh, .NET, and Go steps installed in a
temporary home. `install-packages.sh` has run only as a dry run and with every listed package installed already, so
installing through `sudo` is not yet verified. The checks run linking and setup acting for Linux in a temporary home.

## Customize

- **Your own copy:** fork this repository and clone the fork. Nothing in it is tied to one machine, user name, or path:
  the helpers find the home and Documents as they run. Change `CODEOWNERS`, the account GitHub asks to review pull
  requests, to yours; keep `LICENSE`'s copyright notice, as the MIT License asks; and keep what belongs to one machine
  in `local.ps1`, which is never linked.
- **This machine:** put settings in `~\.config\powershell\profile.d\local.ps1`. It loads after the snippets whose names
  sort before it, such as `00-psreadline.ps1`, so it can replace what they set, and before `oh-my-posh.ps1`, which reads
  its settings.
- **Prompt theme:** set `OHMYPOSH_THEME`, in `local.ps1` or your user environment variables, to the name of a theme in
  `~\.config\oh-my-posh\themes` (without `.omp.json`) or the path to any theme file. Every bundled theme except
  `jandedobbeleer` starts with the date and time at the left. The clock format is the `time_format` of a theme's `time`
  segment, a Go time layout; change it in the theme files themselves, which every machine and the sister repositories
  share.
- **Another prompt, such as Starship:** decline the `oh-my-posh` setup step, or set `OHMYPOSH_THEME` to `none`, and
  start yours in `local.ps1`; with neither, PowerShell's own prompt stays.
- **Another font:** `install-font.ps1 -Path FILE` installs one you have, and `install-font.ps1 -Id PACKAGE` one from
  winget, whose list `winget search --source winget-font ""` prints after `winget source update --name winget-font`.
  Then pick it in Windows Terminal's settings, which win over the fragment.
- **Environment defaults:** set `POWERSHELL_UPDATECHECK`, `POWERSHELL_TELEMETRY_OPTOUT`, or `DO_NOT_TRACK` yourself, and
  the profile keeps your value.
- **Packages:** add an entry to `packages.psd1` with the package's ID from `winget show`, which `--exact` matches case
  and all. Its header shows the PATH edits that Make and MSYS2's gcc need, since neither puts its command on PATH.
- **Tab completion for another tool:** when it writes its own, add a line to `local.ps1`, such as
  `Register-LazyCompletion helm { helm completion powershell }`; PowerShell's `Register-ArgumentCompleter` does anything
  else.
- **VS Code extensions:** edit `extensions.txt` (standard), `extensions-ai.txt`, `extensions-additional.txt`, or
  `extensions-devtools.txt` in `home/.config/vscode/`; `code --list-extensions` prints what you have.
- **WSL packages:** add a line to `home/wsl/.config/dotfiles/packages.txt` with the package's name and, after `#`, what
  it is for; `homeskillet wsl setup .` installs it when missing. Settings for the distribution alone go in its
  `~/.bashrc.d/local.sh`, which the `wsl-local` step creates. There, `bind '"\C-r": reverse-search-history'` gives
  Ctrl+R back to Bash.
- **Toolchains:** set `DOTNET_INSTALL_DIR` or `GO_INSTALL_DIR` to install elsewhere; `dotnet.ps1` and `golang.ps1`
  follow them too. Set `GOPATH`, `GOBIN`, and other Go settings with `go env -w`, which Go saves outside this
  repository.

## Troubleshooting

- **VS Code asks to relaunch the terminal:** hover over the warning to see which extension asks. For Python, run
  `init-vscode.ps1`. Python Debugger asks when you first open a Python file after the terminal, and has no setting to
  stop it; new terminals are not affected. If you do not debug Python, disable it in the Extensions view; the Python
  extension installs it again if you remove it.
- **The prompt shows boxes or question marks:** the terminal font is not a Nerd Font. Run the `meslo-nerd-font` step,
  then select `MesloLGM Nerd Font` in the terminal's settings; the Windows Terminal fragment does this for its
  PowerShell profile.
- **No prompt theme:** check `oh-my-posh version`, and that `OHMYPOSH_THEME` names a theme that exists in
  `~\.config\oh-my-posh\themes`. The prompt loads only in interactive sessions.
- **The prompt is slow in a Git repository, or glitches:** `POSH_STREAMING` turns on Oh My Posh's
  [streaming](https://ohmyposh.dev/docs/configuration/streaming), a beta feature, which shows the prompt before its slow
  parts are ready. Oh My Posh keeps the prompt it generated earlier, so run `oh-my-posh cache clear` and open a new
  terminal after first getting this profile or changing the value. Set it to 0 in `local.ps1` if a terminal draws it
  wrong.
- **The profile does not load:** run `init-profile.ps1`. It says whether `$PROFILE.CurrentUserAllHosts` is the stub or
  another file, which `-Force` backs up and replaces. The stub loads nothing until `~\.config\powershell\profile.ps1`
  exists.
- **Something runs twice:** `$PROFILE` still holds an old copy of the profile; see [The Host
  Profile](#the-host-profile).
- **A change to the profile does not show:** run `reload` at the prompt. A change that removes something needs a new
  terminal (see [Reload](#reload)).
- **A new session starts slowly:** time the profile at the prompt with `Measure-Command { . $PROFILE.CurrentUserAllHosts
  }`, then move snippets out of `profile.d` one at a time to find the slow one. The prompt runs `oh-my-posh init` once
  per interactive session.
- **A newer PowerShell is out, but `winget upgrade` finds nothing:** since 7.7, PowerShell for Windows comes as a
  package and no longer as an MSI, and the two install side by side. winget can report the package as up to date while
  terminals still start the MSI's copy in `C:\Program Files\PowerShell\7`. `update-pwsh` compares the version that is
  running, and `update-pwsh major` installs the newest and prints the command to start it, for the terminal's settings.
- **VS Code still starts an older PowerShell:** its PowerShell extension starts the MSI's copy for as long as that is
  installed, whatever the terminal profile says, and `pwsh` on PATH finds it first too. `update-pwsh`, run in the newer
  PowerShell, prints the `winget uninstall` command that removes it. Close what runs the old copy, VS Code included, and
  run that in Command Prompt. If winget fails, uninstall it in Settings. The uninstall itself is not yet verified here.
- **Ctrl+C does not copy in VS Code's terminal:** run `init-vscode.ps1`. In a program that takes the mouse, such as vim
  or tmux, hold Shift while selecting.
- **`python` opens the Microsoft Store, or says Python was not found:** that is Windows' placeholder. Run the `python`
  setup step, or `uv python install --default`, and open a new terminal; `~\.local\bin` must come before
  `AppData\Local\Microsoft\WindowsApps` in your user Path.
- **homeskillet cannot create a link, or install itself:** Developer Mode is off. Turn it on in Settings under For
  developers, which `homeskillet prepare` opens for you, or with `enable-developer-mode.ps1`.
- **`homeskillet` is not found:** it is in `~\.local\bin`. The profile adds that folder in PowerShell; for other
  programs, add it to your user Path in Settings (search for environment variables) and open a new terminal.
- **`install-packages.ps1` fails on a package:** the package's line shows winget's exit code, which `winget error CODE`
  explains, and winget's own output, including the installer's log path. Under `homeskillet setup`, everything between
  the step's prompt and its exit status is the step's own output. Git for Windows refuses to upgrade while any program
  runs from its folder, and under winget it cancels rather than asks: close Git Bash and programs started from it, stop
  the GnuPG agents Git's own `gpg` starts with `& "$env:ProgramFiles\Git\usr\bin\gpgconf.exe" --kill all`, and run
  `install-packages.ps1` again. The log lists the programs it found.
- **`wsl-packages` says a package needs sudo:** run `homeskillet wsl setup .` without `--yes`, in a terminal, so `sudo`
  can ask for your Linux password.
- **`homeskillet wsl link .` reports conflicts:** Ubuntu's own `~/.bashrc` and `~/.bash_logout` are in the way; move
  what you need from them to `~/.bashrc.d/local.sh`, then run `homeskillet wsl link . --force`, which backs them up
  first.
- **A change in `home/wsl/` does not show in WSL:** links there lead into homeskillet's copy of the clone; run
  `homeskillet wsl link .` to update it, then open a new WSL shell.
- **Ctrl+R, Ctrl+T, or Alt+C opens no list in WSL:** `bind -X` should name `__fzf_history__`. If it does not, run
  `homeskillet wsl link .` and the `wsl-packages` step, then open a new WSL shell; Windows' own fzf does not count. If
  it does, the terminal takes the key first; look in its shortcuts.
- **`go` is not found in WSL:** `install-go.sh` links it into `~/.local/bin`, which `.bashrc` puts on PATH; open a new
  WSL shell.
- **A program a step installed is not found:** winget adds programs to PATH for new processes only. Open a new terminal;
  the profile also picks up PATH entries saved since the terminal started.
- **`Add-SshKey` says the agent is not running:** set the service to start at boot, as shown under
  [Snippets](#snippets).
- **A program outside PowerShell runs another `go` or `dotnet`:** the per-user toolchains lead PATH only in PowerShell,
  so programs started from the Start menu find what your saved PATH lists, such as Go's installer's `C:\Program
  Files\Go\bin`. Start them from PowerShell, point them at the toolchain, or uninstall the other one (`winget uninstall
  --id GoLang.Go`). `install-go.ps1` names the other `go` when it finds one.
- **A build does not see `GITHUB_TOKEN`:** the terminal started before `set-gh-token` ran; open a new one.
- **`gh auth login` says `GITHUB_TOKEN` is being used for authentication:** gh uses the token instead of its own login.
  Run `Set-GitHubToken -Remove` to go back to gh's login, or `Remove-Item Env:GITHUB_TOKEN` for this session only.
- **A commit is blocked:** the hook prints each problem as `file:line: reason`, without the secret. Remove the secret,
  or for a reviewed false positive add a `secret-scan: allow` comment or a `!path` exception to `.gitignore`. `git
  commit --no-verify` skips the hook, but CI still runs the scan.

## Secrets

This repository is public. [.gitignore](.gitignore) ignores credential, key, history, and environment files anywhere,
including under `home/`. The pre-commit hook, [.githooks/pre-commit](.githooks/pre-commit), runs
[scripts/check-secrets.sh](scripts/check-secrets.sh) on what each commit adds, and CI runs it on every tracked file.
Tokens the profile's commands save, such as `GITHUB_TOKEN`, go to your user environment variables, never to a file here.
Turn the hook on once per clone:

```sh
git config core.hooksPath .githooks
```

## Checks

The checks run in Git Bash on Windows, and with Bash on Linux and macOS:

```sh
bash tests/check.sh                               # profile, helpers, manifests, and home/wsl
bash tests/check.sh "$(command -v homeskillet)"   # also check, link, status, unlink, and setup --dry-run
bash scripts/check-secrets.sh --all
```

They lint PowerShell with
[PSScriptAnalyzer](https://learn.microsoft.com/powershell/utility-modules/psscriptanalyzer/overview) when it is
installed (`Install-PSResource PSScriptAnalyzer -Scope CurrentUser`), under
[scripts/PSScriptAnalyzerSettings.psd1](scripts/PSScriptAnalyzerSettings.psd1); point VS Code's
`powershell.scriptAnalysis.settingsPath` at that file to see the same findings in the editor.

`tests/check.sh` runs everything in temporary homes, with stand-ins for winget, apt, VS Code, and downloads, so it
installs nothing and never changes your real settings. Given homeskillet, it acts for Windows and then for WSL from any
system. With `dotfiles-linux` and `dotfiles-macos` cloned beside this repository, it also requires the files they share
to match. A check whose tool is missing is reported as skipped. It stops at the first failure and exits 0 when every
check passes, 1 when one fails, and 2 on a usage error.

GitHub Actions runs the checks and ShellCheck on Ubuntu on every push and pull request, with the homeskillet release
`HOMESKILLET_VERSION` in [checks.yml](.github/workflows/checks.yml) names; raise it when homeskillet releases a new
version.

[.pre-commit-config.yaml](.pre-commit-config.yaml) adds optional checks for [pre-commit](https://pre-commit.com), such
as YAML and JSON syntax, whitespace, executable bits, private keys, and emoji
([demojify](https://github.com/nicholashoule/demojify-sanitize)). When pre-commit is installed, the hook runs them on
staged files after its own checks; `pre-commit install` refuses to run, because `core.hooksPath` is set, and is not
needed:

```sh
pre-commit install-hooks    # once per clone, so commits never wait on the network
pre-commit run --all-files  # every check on every tracked file (SKIP=shellcheck without Docker)
pre-commit autoupdate       # refresh the pinned hook versions
```

## Contributing

[AGENTS.md](AGENTS.md) lists the conventions for changes and the checks to run before finishing.

## License and Credits

Released under the [MIT License](LICENSE). The prompt themes in
[home/.config/oh-my-posh/themes/](home/.config/oh-my-posh/themes/) come from [Oh My
Posh](https://github.com/JanDeDobbeleer/oh-my-posh), also released under the MIT License, and are identical to those in
`dotfiles-linux` and `dotfiles-macos`. Every theme except `jandedobbeleer` starts its top line with the date and time on
a 12-hour clock (`Sun Oct 25 03:51:28 AM UTC 2026`): `bubbles` and `bubblesextra` add it at the left and move the right
side of that line to a line of its own when both do not fit (`"overflow": "break"`), and `emodipt` shows the full date
in its bracketed clock instead of only the time, and the full path instead of `..` for each parent folder.
`jandedobbeleer`, which keeps its clock on the right, is the upstream file unchanged.
