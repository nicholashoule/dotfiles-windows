# Set up VS Code: hide extension recommendations, turn its telemetry off, make Ctrl+C copy and Ctrl+V paste in its
# terminal, and stop the Python extension from asking to relaunch it.
# Author: Nicholas Houle (https://github.com/nicholashoule)
#
# Usage: init-vscode.ps1 [-DryRun]
#
# Adds to settings.json what hides recommendations: the pop-ups, the Extensions view's Recommended section, and the
# suggestions in the remote menu. It also turns off the Python extension's shell integration, which changes the
# environment of terminals already open each time the extension starts, so VS Code asks to relaunch them. A ruler marks
# column 120, the line length here, which Prettier wraps at too where no project says otherwise. Adds to
# keybindings.json Ctrl+C, which copies the selection and clears it, and with nothing selected still reaches the program
# as an interrupt, and Ctrl+V, which pastes; VS Code binds both on Windows, but an extension can replace its keys and
# not yours. It covers VS Code, VS Code Insiders, and VSCodium, and each profile of theirs, wherever one is in use, or
# VS Code alone when none is. VS Code writes these files, so they are changed here instead of linked. What a file
# already sets, even in a comment, stays as it is, and the old file is kept as FILE.bak.DATE-TIME. A file must open with
# a line holding only { or [, as VS Code writes it. -DryRun only reports what would happen.
# Exit status: 0 when everything is set, 1 on failure, 2 for usage errors.
# Runs on PowerShell 7.
# https://code.visualstudio.com/docs/configure/settings
# Invoke-Main and the functions it calls read these from the script scope, which the analyzer does not follow.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '',
    Justification = 'Invoke-Main reads the parameters')]
[CmdletBinding(PositionalBinding = $false)]
param([switch]$DryRun, [switch]$Help, [Parameter(ValueFromRemainingArguments)] [object[]]$Unexpected)

$ErrorActionPreference = 'Stop'

# Each setting and its line. VS Code calls showRecommendationsOnlyOnDemand deprecated, but nothing else in a settings
# file hides the Recommended section.
$Settings = [ordered]@{
    'telemetry.telemetryLevel'                               = '    "telemetry.telemetryLevel": "off"'
    'extensions.ignoreRecommendations'                       = '    "extensions.ignoreRecommendations": true'
    'extensions.showRecommendationsOnlyOnDemand'             = '    "extensions.showRecommendationsOnlyOnDemand": true'
    'workbench.remoteIndicator.showExtensionRecommendations' = '    "workbench.remoteIndicator.showExtensionRecommendations": false'
    'python.terminal.shellIntegration.enabled'               = '    "python.terminal.shellIntegration.enabled": false'
    'editor.rulers'                                          = '    "editor.rulers": [120]'
    'prettier.printWidth'                                    = '    "prettier.printWidth": 120'
}

# Each command and its key binding.
$Bindings = [ordered]@{
    'workbench.action.terminal.copyAndClearSelection' = @'
    { "key": "ctrl+c", "command": "workbench.action.terminal.copyAndClearSelection",
      "when": "terminalFocus && terminalTextSelected || terminalTextSelectedInFocused" }
'@
    'workbench.action.terminal.paste'                 = @'
    { "key": "ctrl+v", "command": "workbench.action.terminal.paste", "when": "terminalFocus" }
'@
}

# Stop-Helper MESSAGE prints an error message and exits with status 1.
function Stop-Helper {
    param([string]$Message)
    [Console]::Error.WriteLine("init-vscode.ps1: $Message")
    exit 1
}

# Write-Usage prints the usage line and what the helper does.
function Write-Usage {
    'Usage: init-vscode.ps1 [-DryRun]'
    'Hides extension recommendations in VS Code, turns its telemetry off, and makes'
    'Ctrl+C copy and Ctrl+V paste in its terminal, keeping what you set yourself.'
}

# Stop-Usage MESSAGE prints MESSAGE and the usage to stderr, and exits with status 2.
function Stop-Usage {
    param([string]$Message)
    [Console]::Error.WriteLine("init-vscode.ps1: $Message")
    Write-Usage | ForEach-Object { [Console]::Error.WriteLine($_) }
    exit 2
}

# Get-SettingsFolder prints the folder of each VS Code in use and of each of its profiles, or VS Code's alone when none
# is in use.
function Get-SettingsFolder {
    $homeDir = if ($env:HOME) { $env:HOME } else { $HOME }
    $folders = 'Code', 'Code - Insiders', 'VSCodium' | ForEach-Object { Join-Path $homeDir "AppData/Roaming/$_/User" }
    $used = @($folders | Where-Object { Test-Path -LiteralPath $_ -PathType Container })
    if (-not $used) { $used = @($folders[0]) }
    foreach ($folder in $used) {
        $folder
        # A profile's folder holds its settings; others there hold none.
        Get-ChildItem -LiteralPath (Join-Path $folder 'profiles') -Directory -ErrorAction Ignore |
            Where-Object { Get-ChildItem -LiteralPath $_.FullName -Filter '*.json' -File } | ForEach-Object FullName
    }
}

# Add-Entry FILE OPEN CLOSE ENTRIES adds the ENTRIES whose names FILE lacks first after its line holding only OPEN,
# where your own later ones win, creating FILE when there is none. It throws, leaving FILE alone, without such a line.
function Add-Entry {
    param([string]$File, [string]$Open, [string]$Close, [System.Collections.Specialized.OrderedDictionary]$Entries)
    $text = if (Test-Path -LiteralPath $File -PathType Leaf) { Get-Content -LiteralPath $File -Raw }
    $exists = [bool]$text
    if (-not $exists -or $text.Trim() -eq "$Open$Close") { $text = "$Open`n$Close`n" }
    $missing = @($Entries.Keys | Where-Object { -not $text.Contains("""$_""") })
    if (-not $missing) {
        "Already set: $File"
        return
    }
    $added = ($missing | ForEach-Object { $Entries[$_] -replace "`r" }) -join ",`n"
    $start = [regex]::Match($text, "(?m)^[ \t]*$([regex]::Escape($Open))[ \t]*\r?\n")
    if (-not $start.Success) { throw "$File has no line holding only $Open; add these yourself:`n$added" }
    $names = ($missing -join ', ') -replace 'workbench\.action\.terminal\.copyAndClearSelection', 'Ctrl+C' `
        -replace 'workbench\.action\.terminal\.paste', 'Ctrl+V'
    if ($DryRun) {
        "Would add to ${File}: $names"
        return
    }
    $end = $start.Index + $start.Length
    $rest = $text.Substring($end)
    # A file with no entries takes no comma after its last new one.
    $comma = if ($rest -match '^\s*[]}]') { '' } else { ',' }
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $File)
    if ($exists) { Copy-Item -LiteralPath $File -Destination "$File.bak.$(Get-Date -Format 'yyyyMMdd-HHmmss')" }
    [System.IO.File]::WriteAllText($File, $text.Substring(0, $end) + $added + "$comma`n" + $rest)
    "Added to ${File}: $names"
}

# Invoke-Main updates both files of every VS Code, and fails if any could not be.
function Invoke-Main {
    if ($Help) {
        Write-Usage
        exit 0
    }
    if ($Unexpected.Count) {
        Stop-Usage "unexpected argument $($Unexpected -join ' ')"
    }
    $failed = @(foreach ($folder in Get-SettingsFolder) {
            foreach ($name in 'settings.json', 'keybindings.json') {
                $open, $close, $entries = if ($name -eq 'settings.json') { '{', '}', $Settings } else { '[', ']', $Bindings }
                try {
                    Add-Entry (Join-Path $folder $name) $open $close $entries | ForEach-Object { [Console]::Out.WriteLine($_) }
                } catch {
                    $_.Exception.Message
                }
            }
        })
    if ($failed) { Stop-Helper ($failed -join "`n") }
}

Invoke-Main
