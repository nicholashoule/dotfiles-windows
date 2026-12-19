# Functions
# https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_functions
# General-purpose commands; tool-specific ones live in that tool's file.

# hist PATTERN searches this session's history by regular expression; Ctrl+R searches the history saved from every
# session.
function hist {
    param([string]$Pattern)
    Get-History | Where-Object CommandLine -Match $Pattern
}

# edit-last opens the last command in VS Code, for turning it into a script.
function edit-last {
    if (-not (Get-Command code -ErrorAction Ignore)) {
        Write-Warning 'edit-last needs VS Code: the code command is not on PATH.'
        return
    }
    $file = Join-Path ([System.IO.Path]::GetTempPath()) "edit-last-$PID.ps1"
    (Get-History -Count 1).CommandLine | Set-Content -LiteralPath $file
    code $file
}

# cdl [PATH] changes to PATH, or to the home directory, and lists it, as in Bash and zsh. When it cannot change there,
# it lists nothing.
function cdl {
    [CmdletBinding()]
    param([Parameter(ValueFromPipeline)][string]$Path = $HOME)
    process {
        Set-Location -Path $Path
        if ($?) { Get-ChildItem }
    }
}

# cddl goes to Downloads: the folder Windows has on record under the ID of the Downloads folder, since Settings can move
# it, or else Downloads in the home directory.
# https://learn.microsoft.com/windows/win32/shell/knownfolderid
function cddl {
    [CmdletBinding()]
    param()
    $folders = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $downloads = Get-ItemProperty -LiteralPath $folders -ErrorAction Ignore |
        Select-Object -ExpandProperty '{374DE290-123F-4565-9164-39C4925E467B}' -ErrorAction Ignore
    if (-not $downloads) { $downloads = Join-Path $HOME 'Downloads' }
    Set-Location -LiteralPath $downloads
}

# reload runs the profile again in this session, so edited or newly linked snippets take effect without opening another
# terminal; run it at the prompt. PowerShell cannot replace itself as exec does, and a script dot-sourced inside a
# function defines its commands in that function's scope, which ends with it. So reload comes from a module: its body
# runs in the module's scope, and the script block it dot-sources, written outside the module, runs in the scope reload
# was called from, the prompt's, as the profile does at startup. Running the profile again is safe: its defaults yield
# to values already set, it adds each PATH entry once, 00-psreadline.ps1 keeps key bindings, and oh-my-posh.ps1 replaces
# the prompt rather than adding another. What an edit removes, such as a function or a PATH entry, stays until a new
# terminal, and the host's own $PROFILE does not run again.
$null = New-Module -Name dotfiles-reload -ArgumentList { . "$HOME/.config/powershell/profile.ps1" } -ScriptBlock {
    $script:ProfileBlock = $args[0]
    function reload {
        [CmdletBinding()]
        param()
        if (-not (Test-Path -LiteralPath "$HOME/.config/powershell/profile.ps1" -PathType Leaf)) {
            Write-Warning "reload: there is no profile at $HOME/.config/powershell/profile.ps1."
            return
        }
        . $script:ProfileBlock
    }
}

# Update-WingetPackage ID upgrades one winget package, matched by its exact ID from the winget source, as packages.psd1
# lists them. The update-* commands use it.
function Update-WingetPackage {
    param([Parameter(Mandatory)][string]$Id)
    if (-not (Get-Command winget -ErrorAction Ignore)) {
        Write-Warning 'winget is not available: install App Installer from the Microsoft Store.'
        return
    }
    winget upgrade --id $Id --exact --source winget --accept-source-agreements --accept-package-agreements
}

# Get-PowerShellVersion (pwsh-version) prints the version this session runs and the folder it runs from, which tells two
# installed copies apart. `pwsh --version` answers for the first pwsh on PATH, which can be the other one.
function Get-PowerShellVersion { "PowerShell $($PSVersionTable.PSVersion) from $PSHOME" }
Set-Alias pwsh-version Get-PowerShellVersion

# Get-PowerShellRelease prints the stable versions winget offers, newest first.
function Get-PowerShellRelease {
    winget show --id Microsoft.PowerShell --exact --source winget --versions --accept-source-agreements |
        Where-Object { $_ -match '^\s*\d+(\.\d+){3}\s*$' } |
        ForEach-Object { [version]$_.Trim() } | Sort-Object -Descending
}

# Get-PowerShellInstaller prints winget's name for the kind of installer this session's PowerShell came from: msix for
# the packaged one, wix for the MSI, and nothing for any other, such as a ZIP file, which winget does not upgrade.
function Get-PowerShellInstaller {
    if ($PSHOME -match '[\\/]WindowsApps[\\/]') { return 'msix' }
    if ($env:ProgramFiles -and $PSHOME -like (Join-Path $env:ProgramFiles 'PowerShell\*')) { return 'wix' }
}

# Get-PackagedPowerShell prints the path of the packaged PowerShell's command, which Windows keeps in a folder named for
# the package, or nothing without it.
function Get-PackagedPowerShell {
    if (-not $env:LOCALAPPDATA) { return }
    $command = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\Microsoft.PowerShell_8wekyb3d8bbwe\pwsh.exe'
    if (Test-Path -LiteralPath $command) { $command }
}

# Get-MsiPowerShellVersion prints the version of the MSI's copy, or nothing without one.
function Get-MsiPowerShellVersion {
    if (-not $env:ProgramFiles) { return }
    $command = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
    if (Test-Path -LiteralPath $command) { [version](Get-Item -LiteralPath $command).VersionInfo.FileVersion }
}

# Get-MsiPowerShellNotice VERSION says how to remove the MSI's copy when it is older than VERSION, the packaged one.
# Installing the package does not replace it, and what looks for PowerShell in Program Files or on PATH finds it first.
# winget finds only the package by ID; the MSI's name has the 7, the package's not.
function Get-MsiPowerShellNotice {
    param([Parameter(Mandatory)][version]$Version)
    $msi = Get-MsiPowerShellVersion
    if (-not $msi -or $msi -ge $Version) { return }
    "The MSI's PowerShell $($msi.ToString(3)) is still installed, and VS Code's PowerShell extension and PATH find it first."
    "To remove it, close what runs it, VS Code included, and run this in Command Prompt: winget uninstall --name `"PowerShell 7`""
}

# Install-PowerShellRelease installs one version with one kind of installer. --force skips winget's search for an
# installed copy, which can find the other kind and stop there; it does not skip the installer's hash check.
function Install-PowerShellRelease {
    param([Parameter(Mandatory)][version]$Version, [Parameter(Mandatory)][string]$Installer)
    winget install --id Microsoft.PowerShell --exact --source winget --version $Version --installer-type $Installer --force --accept-source-agreements --accept-package-agreements
}

# Update-PowerShell (update-pwsh) [minor|major] upgrades the PowerShell this session runs. minor, the default, stays in
# its release line, such as 7.6, and says when a newer line is out; major moves to the newest. Since 7.7, PowerShell for
# Windows comes as a package and no longer as an MSI, and the two install side by side. `winget upgrade` then finds the
# package up to date while terminals still open the MSI's older one, so this compares the version that is running, and
# says how to remove an MSI's copy that a newer package leaves behind. Open a new terminal afterward to run the new
# version.
# https://github.com/PowerShell/PowerShell/releases
function Update-PowerShell {
    param([ValidateSet('minor', 'major')][string]$To = 'minor')
    if (-not (Get-Command winget -ErrorAction Ignore)) {
        Write-Warning 'winget is not available: install App Installer from the Microsoft Store.'
        return
    }
    $current = $PSVersionTable.PSVersion
    if ($current.PreReleaseLabel) {
        Write-Warning "This session runs the preview $current; update-pwsh upgrades stable versions only."
        return
    }
    $running = [version]::new($current.Major, $current.Minor, $current.Patch, 0)
    $releases = @(Get-PowerShellRelease)
    if ($releases.Count -eq 0) {
        Write-Warning 'winget listed no PowerShell versions: check your connection and try again.'
        return
    }
    $newest = $releases[0]
    $line = "$($running.Major).$($running.Minor)"

    if ($To -eq 'minor') {
        $patch = $releases | Where-Object { "$($_.Major).$($_.Minor)" -eq $line } | Select-Object -First 1
        $installer = Get-PowerShellInstaller
        if ($patch -le $running) {
            "PowerShell $current is the newest $line release."
            if ($installer -eq 'msix') { Get-MsiPowerShellNotice $running }
        } elseif ($installer) {
            Install-PowerShellRelease $patch $installer
        } else {
            Write-Warning "PowerShell $($patch.ToString(3)) is out, but winget did not install the one in $PSHOME; upgrade it the way you installed it."
        }
        if ($newest -gt $running -and "$($newest.Major).$($newest.Minor)" -ne $line) {
            "PowerShell $($newest.ToString(3)) is also out, in a newer release line: run update-pwsh major to move to it."
        }
        return
    }

    if ($newest -le $running) {
        "PowerShell $current is the newest release."
        if ((Get-PowerShellInstaller) -eq 'msix') { Get-MsiPowerShellNotice $running }
        return
    }
    $packaged = Get-PackagedPowerShell
    $installed = if ($packaged) { & $packaged -NoLogo -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' }
    if (-not $installed -or [semver]$installed -lt [semver]$newest.ToString(3)) {
        Install-PowerShellRelease $newest 'msix'
        if ($LASTEXITCODE -ne 0) { return }
        $packaged = Get-PackagedPowerShell
    }
    if ($packaged -and (Get-PowerShellInstaller) -ne 'msix') {
        "PowerShell $($newest.ToString(3)) is installed beside $current, which this terminal runs from $PSHOME."
        "To use it, set your terminals to start $packaged"
        Get-MsiPowerShellNotice $newest
    }
}
Set-Alias update-pwsh Update-PowerShell
