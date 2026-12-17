# Install Visual Studio Code, with winget, and its extensions.
# Author: Nicholas Houle (https://github.com/nicholashoule)
#
# Usage: install-vscode.ps1 [-Path FILE] [-NoExtensions | -Remove] [-DryRun]
#
# Nothing happens to a VS Code that is already here, which updates itself. Then it installs the extensions FILE,
# ~\.config\vscode\extensions.txt by default, names, one ID per line, such as golang.go; blank lines and text after # are
# ignored. Installed ones are left alone, since VS Code updates them itself, and it succeeds only when VS Code lists
# every one afterward. -NoExtensions installs VS Code alone. -Remove installs nothing and uninstalls the extensions
# FILE, ~\.config\vscode\extensions-replaced.txt by default, names instead. -DryRun only reports. code is found in VS Code's
# own folders even before a new terminal has it on PATH.
# Exit status: 0 on success, 1 on failure, 2 for usage errors.
# Runs on PowerShell 7.
# https://code.visualstudio.com/docs/setup/windows
# Invoke-Main reads these from the script scope, which the analyzer does not follow. -Path is named only, so a stray
# word is a usage error instead of a FILE.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '',
    Justification = 'Invoke-Main reads the parameters')]
[CmdletBinding(PositionalBinding = $false)]
param(
    [string]$Path, [switch]$NoExtensions, [switch]$Remove, [switch]$DryRun, [switch]$Help,
    [Parameter(ValueFromRemainingArguments)] [object[]]$Unexpected
)

$ErrorActionPreference = 'Stop'

# Stop-Helper MESSAGE prints an error message and exits with status 1.
function Stop-Helper {
    param([string]$Message)
    [Console]::Error.WriteLine("install-vscode.ps1: $Message")
    exit 1
}

# Write-Usage prints the usage line and what the helper does.
function Write-Usage {
    'Usage: install-vscode.ps1 [-Path FILE] [-NoExtensions | -Remove] [-DryRun]'
    'Installs VS Code unless it is here, then the extensions FILE'
    '(~\.config\vscode\extensions.txt) names, one ID per line, that are missing.'
    '-Remove uninstalls those FILE (extensions-replaced.txt there) names instead.'
}

# Stop-Usage MESSAGE prints MESSAGE and the usage to stderr, and exits with status 2.
function Stop-Usage {
    param([string]$Message)
    [Console]::Error.WriteLine("install-vscode.ps1: $Message")
    Write-Usage | ForEach-Object { [Console]::Error.WriteLine($_) }
    exit 2
}

# Find-Code prints the code command to run, on PATH or where VS Code's user and system installers put it, or nothing
# without one.
function Find-Code {
    $command = Get-Command code -CommandType Application, ExternalScript -ErrorAction Ignore | Select-Object -First 1
    if ($command) { return $command.Source }
    foreach ($root in $env:LOCALAPPDATA, $env:ProgramFiles) {
        if (-not $root) { continue }
        $folder = if ($root -eq $env:LOCALAPPDATA) { 'Programs/Microsoft VS Code' } else { 'Microsoft VS Code' }
        $file = Join-Path $root "$folder/bin/code.cmd"
        if (Test-Path -LiteralPath $file -PathType Leaf) { return $file }
    }
}

# Get-InstalledExtension CODE prints the ID of each extension VS Code lists.
function Get-InstalledExtension {
    param([string]$Code)
    $lines = & $Code --list-extensions
    if ($LASTEXITCODE -ne 0) {
        Stop-Helper 'code --list-extensions failed; run it yourself to see why, with VS Code closed if it is updating'
    }
    $lines
}

# Read-List FILE prints each extension FILE names, and stops, naming it, on a line that is not an extension ID,
# PUBLISHER.NAME.
function Read-List {
    param([string]$File)
    foreach ($line in Get-Content -LiteralPath $File) {
        $id = ($line -replace '#.*').Trim()
        if (-not $id) { continue }
        if ($id -notmatch '^[a-z0-9][a-z0-9-]*\.[a-z0-9][a-z0-9._-]*$') {
            Stop-Helper "$File names $id, which is not an extension ID such as golang.go; code --list-extensions prints yours"
        }
        $id
    }
}

# Install-Extension CODE FILE installs the extensions FILE names that are missing, with the command CODE, and checks
# they installed.
function Install-Extension {
    param([string]$Code, [string]$File)
    $names = @(Read-List $File)
    # -notcontains compares without case, as VS Code compares IDs.
    $installed = @(Get-InstalledExtension $Code)
    $missing = @($names | Where-Object { $installed -notcontains $_ })
    if (-not $missing) {
        'Every listed extension is installed.'
        return
    }
    if ($DryRun) {
        "Would install: $missing"
        return
    }
    "Installing: $missing"
    # One failure does not stop the others, so what is installed afterward, not the exit status, says which failed.
    $install = @($missing | ForEach-Object { '--install-extension'; $_ })
    $output = & $Code @install 2>&1
    $installed = @(Get-InstalledExtension $Code)
    # VS Code does not list those it comes with, such as Copilot Chat, and says they are already installed instead.
    $installed += @($output | Where-Object { "$_" -match "^Extension '([^']+)'.* is already installed" } | ForEach-Object { $Matches[1] })
    $failed = @($missing | Where-Object { $installed -notcontains $_ })
    if ($failed) {
        $output | ForEach-Object { [Console]::Error.WriteLine("    $_") }
        Stop-Helper "not installed: $failed; see VS Code's output above, then check each ID on https://marketplace.visualstudio.com/vscode or remove it from $File"
    }
    'Installed every missing extension.'
}

# Uninstall-Extension CODE FILE uninstalls the extensions FILE names that are installed, with the command CODE, and checks
# they are gone.
function Uninstall-Extension {
    param([string]$Code, [string]$File)
    $names = @(Read-List $File)
    $present = @(Get-InstalledExtension $Code | Where-Object { $names -contains $_ })
    if (-not $present) {
        'No replaced extension is installed.'
        return
    }
    if ($DryRun) {
        "Would remove: $present"
        return
    }
    "Removing: $present"
    $arguments = @($present | ForEach-Object { '--uninstall-extension'; $_ })
    $output = & $Code @arguments 2>&1
    $left = @(Get-InstalledExtension $Code | Where-Object { $present -contains $_ })
    if ($left) {
        $output | ForEach-Object { [Console]::Error.WriteLine("    $_") }
        Stop-Helper "not removed: $left; see VS Code's output above, and remove first any extension that needs it"
    }
    'Removed every replaced extension.'
}

# Invoke-Main installs VS Code unless it is here, then the extensions, or removes those replaced.
function Invoke-Main {
    if ($Help) {
        Write-Usage
        exit 0
    }
    if ($Unexpected.Count) {
        Stop-Usage "unexpected argument $($Unexpected -join ' ')"
    }
    if ($NoExtensions -and $Remove) { Stop-Usage 'give -NoExtensions or -Remove, not both' }
    if (-not $Path) {
        $homeDir = if ($env:HOME) { $env:HOME } else { $HOME }
        $Path = Join-Path $homeDir ".config/vscode/extensions$(if ($Remove) { '-replaced' }).txt"
    }
    if (-not $NoExtensions -and -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Stop-Helper "$Path is missing; link this repository with homeskillet first, pass -Path, or pass -NoExtensions"
    }
    $code = Find-Code
    if ($Remove) {
        if ($code) { Uninstall-Extension $code $Path } else { 'VS Code is not installed; nothing to remove.' }
        return
    }
    if ($code) {
        "VS Code is already installed: $code"
    } elseif ($DryRun) {
        'Would install VS Code, then the extensions'
        return
    } else {
        if (-not (Get-Command winget -ErrorAction Ignore)) {
            Stop-Helper 'winget is not available: install App Installer from the Microsoft Store'
        }
        winget install --id Microsoft.VisualStudioCode --exact --source winget --accept-source-agreements --accept-package-agreements
        $status = $LASTEXITCODE
        $code = Find-Code
        if (-not $code) { Stop-Helper "winget did not install VS Code, exit $status; see its output above" }
        "Installed VS Code: $code"
    }
    if (-not $NoExtensions) { Install-Extension $code $Path }
}

Invoke-Main
