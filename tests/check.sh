#!/usr/bin/env bash
# Regression checks for the PowerShell files and, optionally, the manager.
#
# Usage: bash tests/check.sh [MANAGER]
#
# They run with Bash on Linux and macOS, as CI does on Ubuntu, and in Git Bash on Windows. When pwsh is installed, they
# parse every PowerShell file, and lint it when PSScriptAnalyzer is installed, load the profile and its snippets as a
# machine without its tools would, run the helpers in a temporary home, and parse every JSON file. Passing homeskillet
# as MANAGER, the build for the system the checks run on, also links, checks, and unlinks every file under home/ in a
# temporary home, acting for Windows with --platform windows, and lists the setup steps without running them.
# Exit status: 0 when all checks pass, 1 when a check fails, 2 for usage errors.

# POSIX syntax until bash is confirmed, so `sh tests/check.sh` fails clearly.
if [ -z "${BASH_VERSION:-}" ]; then
    printf 'check.sh: run with bash: bash tests/check.sh\n' >&2
    exit 2
fi
set -euo pipefail
# CDPATH can redirect cd to another directory and make it print the path.
unset CDPATH

# Global variables
REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
readonly REPO
# The profile stub init-profile.ps1 writes, relative to a test home: in Documents, as on a machine whose Documents
# OneDrive does not redirect. The checks always give the helper this path with -Path, so they never touch the real
# profile, which on Windows is wherever Documents is.
readonly STUB=Documents/PowerShell/profile.ps1
# The commands the README documents for the profile.
readonly -a PROFILE_COMMANDS=(
    ls la ll env hist edit-last cdl cddl reload gs gitcm Update-WingetPackage
    Get-PowerShellVersion pwsh-version Update-PowerShell update-pwsh Update-OhMyPosh update-omp Update-Uv
    Set-GitHubToken set-gh-token New-GpgSigningKey new-gpg-key gpg-key-1y gpg-key-5y gpg-key-10y
    Get-GpgPublicKey gpg-pub Copy-GpgPublicKey gpg-pub-copy
    Get-GpgKeyId gpg-keyid Get-GpgKeyIdShort gpg-keyid-short
    Set-GitGpgSigningKey git-sign-key Add-SshKey
)
# PROFILE_CHECK dot-sources CHECK_PROFILE twice, as `. $PROFILE` reloads it in an open session, and prints each variable
# it leaves behind, each error it records in $Error, even one it hides, and each command in CHECK_COMMANDS it does not
# define. Paths and names pass through the environment, which keeps them out of the command text. Automatic variables
# that loops and native commands set are not the profile's.
PROFILE_CHECK=''
IFS= read -r -d '' PROFILE_CHECK <<'POWERSHELL' || true
$before = (Get-Variable).Name
$Error.Clear()
. $env:CHECK_PROFILE
. $env:CHECK_PROFILE
$after = (Get-Variable).Name
$ignored = @($before) + 'before', 'foreach', 'LASTEXITCODE', 'Matches'
$problems = @(
    $after | Where-Object { $_ -notin $ignored } |
        ForEach-Object { "it leaves the variable `$$_ behind" }
    $Error | ForEach-Object { "it records an error: $($_.InvocationInfo.PositionMessage -replace '\s+', ' ')" }
    $env:CHECK_COMMANDS -split ' ' | Where-Object { -not (Get-Command $_ -ErrorAction SilentlyContinue) } |
        ForEach-Object { "it does not define $_" }
)
$problems
if ($problems) { exit 1 }
POWERSHELL
readonly PROFILE_CHECK
# PSREADLINE_CHECK dot-sources 00-psreadline.ps1 with stand-ins for PSReadLine, which only an interactive console loads,
# and prints the history save style unless each command is saved as it runs.
PSREADLINE_CHECK=''
IFS= read -r -d '' PSREADLINE_CHECK <<'POWERSHELL' || true
function Get-Module { $true }
function Get-PSReadLineOption { [pscustomobject]@{ EditMode = 'Emacs' } }
function Set-PSReadLineKeyHandler { }
function Set-PSReadLineOption {
    param($HistorySaveStyle, [Parameter(ValueFromRemainingArguments)]$Other)
    $script:historySaveStyle = $HistorySaveStyle
}
. (Join-Path $HOME '.config/powershell/profile.d/00-psreadline.ps1')
if ($historySaveStyle -ne 'SaveIncrementally') {
    "HistorySaveStyle is '$historySaveStyle'"
    exit 1
}
POWERSHELL
readonly PSREADLINE_CHECK
# RELOAD_CHECK dot-sources CHECK_PROFILE, as an interactive console would, and runs reload twice, printing each way it
# misbehaves. Stand-ins play PSReadLine, loaded and in Emacs mode as on Linux and macOS, and an oh-my-posh whose prompt
# comes from a module named as Oh My Posh's is, and names the run that made it. reload must pick up a new snippet and
# then its edit, print nothing, leave PATH and the variables as they were, record no error, set the edit mode only the
# first time, and keep one Oh My Posh module. Once a stand-in for VS Code's shell integration wraps the prompt, as VS
# Code does after the profile, each reload must put the new prompt inside that one wrapper, keep it when oh-my-posh
# fails, and put PowerShell's own there once the theme is none. The starter local.ps1 has its examples uncommented, so
# its PATH entry must appear once. reload must refuse an argument, and warn when the profile is missing.
RELOAD_CHECK=''
IFS= read -r -d '' RELOAD_CHECK <<'POWERSHELL' || true
$editMode = 'Emacs'
$editModeSets = 0
function Get-Module { if ($args[0] -eq 'PSReadLine') { 'PSReadLine' } else { Microsoft.PowerShell.Core\Get-Module @args } }
function Get-PSReadLineOption { [pscustomobject]@{ EditMode = $global:editMode } }
function Set-PSReadLineOption {
    param($EditMode, $HistorySaveStyle, $PredictionSource, $PredictionViewStyle, $Colors)
    if ($PSBoundParameters.ContainsKey('EditMode')) { $global:editMode = $EditMode; $global:editModeSets++ }
}
function Set-PSReadLineKeyHandler { }
$promptRuns = $initStatus = 0
# Like Oh My Posh's module, this one leaves a prompt that wraps its own in place when it is removed.
function oh-my-posh {
    $global:LASTEXITCODE = $global:initStatus
    $global:promptRuns++
    "New-Module -Name oh-my-posh-core -ScriptBlock { function prompt { 'omp $global:promptRuns> ' } } | Import-Module -Global"
}
. $env:CHECK_PROFILE
$snippet = Join-Path $HOME '.config/powershell/profile.d/zz-reload.ps1'
$profileFile = Join-Path $HOME '.config/powershell/profile.ps1'
$path = $env:PATH
$output = $null
$problems = [System.Collections.Generic.List[string]]::new()
$before = @((Get-Variable).Name) + 'before', 'version', 'foreach', 'LASTEXITCODE', 'Matches'
$Error.Clear()
foreach ($version in 'new', 'edited') {
    Set-Content -LiteralPath $snippet -Value "function Get-ReloadProbe { '$version' }"
    $output = reload *>&1
    if ($output) { $problems.Add("reload printed: $output") }
    if ("$(Get-ReloadProbe)" -ne $version) { $problems.Add("after reload, the $version snippet is not in effect") }
}
if ($env:PATH -ne $path) { $problems.Add("reload changed PATH from $path to $env:PATH") }
$output = @($env:PATH -split ';' | Where-Object { $_ -eq "$HOME\opt\tool\bin" }).Count
if ($output -ne 1) { $problems.Add("local.ps1's PATH example is on PATH $output times") }
(Get-Variable).Name | Where-Object { $_ -notin $before } |
    ForEach-Object { $problems.Add("reload leaves the variable `$$_ behind") }
$Error | ForEach-Object { $problems.Add("reload records an error: $($_.InvocationInfo.PositionMessage -replace '\s+', ' ')") }
if ($editModeSets -ne 1) { $problems.Add("the edit mode was set $editModeSets times, not once") }
if (@(Microsoft.PowerShell.Core\Get-Module oh-my-posh-core).Count -ne 1 -or (Get-Command prompt).ModuleName -ne 'oh-my-posh-core') {
    $problems.Add('reload does not keep a single Oh My Posh prompt')
}
$__VSCodeState = @{ OriginalPrompt = $function:prompt }
function prompt { "vscode[$($__VSCodeState.OriginalPrompt.Invoke())]" }
foreach ($run in 1, 2) {
    $output = reload *>&1
    if ($output) { $problems.Add("reload in VS Code printed: $output") }
    $output = prompt
    if ($output -ne "vscode[omp $promptRuns> ]") { $problems.Add("after reload in VS Code, the prompt of run $promptRuns is: $output") }
}
$initStatus = 1
reload
if ((prompt) -ne $output) { $problems.Add("after oh-my-posh fails, the prompt is: $(prompt)") }
$initStatus = 0
Remove-Item -LiteralPath (Join-Path $HOME '.config/powershell/profile.d/local.ps1')
$env:OHMYPOSH_THEME = 'none'
reload
$output = prompt
if ((Microsoft.PowerShell.Core\Get-Module oh-my-posh-core) -or $output -notlike 'vscode`[PS *`]') { $problems.Add("with the theme none, the prompt in VS Code is: $output") }
try {
    $null = reload now
    $problems.Add('reload accepts an argument')
} catch {
    if ($_.FullyQualifiedErrorId -notlike 'PositionalParameterNotFound,*') { $problems.Add("reload now: $_") }
}
Move-Item -LiteralPath $profileFile -Destination "$profileFile.moved"
$output = reload 3>&1
if ("$output" -notlike 'reload: there is no profile at *') { $problems.Add("without a profile, reload printed: $output") }
$problems
if ($problems) { exit 1 }
POWERSHELL
readonly RELOAD_CHECK
# PARSE_CHECK prints the first syntax error in CHECK_FILE, if any.
PARSE_CHECK=''
IFS= read -r -d '' PARSE_CHECK <<'POWERSHELL' || true
$errors = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile($env:CHECK_FILE, [ref]$null, [ref]$errors)
if ($errors) {
    "line $($errors[0].Extent.StartLineNumber): $($errors[0].Message)"
    exit 1
}
POWERSHELL
readonly PARSE_CHECK
# CD_CHECK dot-sources CHECK_PROFILE and runs cdl and cddl, printing each that misbehaves: cdl must list the directory
# it changes to, given as an argument or piped, go home without one, list nothing when it cannot change, and refuse a
# second argument. cddl must go to the folder a stand-in for the registry names under the right key, or to Downloads in
# the home directory when that names none, also in strict mode, and record no error. Folders are compared by name, since
# paths can be spelled in more than one way on Windows.
CD_CHECK=''
IFS= read -r -d '' CD_CHECK <<'POWERSHELL' || true
. $env:CHECK_PROFILE
$null = New-Item -ItemType Directory -Force -Path (Join-Path $HOME 'list/sub'), (Join-Path $HOME 'Downloads'), (Join-Path $HOME 'Moved')
function Get-Place { Split-Path -Leaf (Get-Location).Path }
$problems = @(
    $output = "$((cdl (Join-Path $HOME 'list')).Name)"
    if ($output -ne 'sub' -or (Get-Place) -ne 'list') { "cdl list printed '$output' in $(Get-Place)" }
    $output = cdl (Join-Path $HOME 'none') 2>$null
    if ($output -or (Get-Place) -ne 'list') { "cdl to a missing directory printed '$output' in $(Get-Place)" }
    $null = cdl
    if ((Get-Place) -ne (Split-Path -Leaf $HOME)) { "cdl alone went to $(Get-Place)" }
    $output = "$((Join-Path $HOME 'list' | cdl).Name)"
    if ($output -ne 'sub' -or (Get-Place) -ne 'list') { "a directory piped to cdl printed '$output' in $(Get-Place)" }
    try { $null = cdl (Join-Path $HOME 'Moved') extra; 'cdl accepts a second argument' } catch { $null = $_ }
    $Error.Clear()
    function Get-ItemProperty {
        param($LiteralPath)
        if ($LiteralPath -eq 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders') {
            [pscustomobject]@{ '{374DE290-123F-4565-9164-39C4925E467B}' = Join-Path $HOME 'Moved' }
        }
    }
    cddl
    if ((Get-Place) -ne 'Moved') { "cddl went to $(Get-Place), not the folder on record" }
    Set-StrictMode -Version Latest
    function Get-ItemProperty { [pscustomobject]@{ Other = 'x' } }
    cddl
    if ((Get-Place) -ne 'Downloads') { "cddl went to $(Get-Place) with no folder on record" }
    Remove-Item Function:Get-ItemProperty
    if (-not $IsWindows) { cddl }
    Set-StrictMode -Off
    $Error | ForEach-Object { "cddl records an error: $_" }
)
$problems
if ($problems) { exit 1 }
POWERSHELL
readonly CD_CHECK
# RETRY_CHECK prints each web request in the helpers in CHECK_DIR that does not pass -MaximumRetryCount 3, and a problem
# when it finds no request at all, so it cannot pass by looking in the wrong place.
RETRY_CHECK=''
IFS= read -r -d '' RETRY_CHECK <<'POWERSHELL' || true
$requests = Get-ChildItem -LiteralPath $env:CHECK_DIR -Filter '*.ps1' | ForEach-Object {
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$null)
    $ast.FindAll({
            $args[0] -is [System.Management.Automation.Language.CommandAst] -and
            $args[0].GetCommandName() -in 'Invoke-WebRequest', 'Invoke-RestMethod', 'iwr', 'irm'
        }, $true)
}
$problems = @(
    if (-not $requests) { 'found no web request' }
    $requests | Where-Object { $_ -and $_.Extent.Text -notmatch ' -MaximumRetryCount 3\b' } |
        ForEach-Object { "$(Split-Path -Leaf $_.Extent.File):$($_.Extent.StartLineNumber) does not retry: $($_.Extent.Text)" }
)
$problems
if ($problems) { exit 1 }
POWERSHELL
readonly RETRY_CHECK
# COMMANDS_CHECK dot-sources CHECK_PROFILE and runs its commands against stand-ins, printing each that misbehaves:
# Update-OhMyPosh must run an exact winget upgrade of its package, and Update-PowerShell must compare the running
# version with those winget lists, for an MSI, a package, and neither, and say how to remove an MSI's copy older than
# the package. Off Windows, where .NET does not save user environment variables, Set-GitHubToken must ignore an empty
# answer, save a trimmed one in the session, and remove it; on Windows it would change the real user environment, so it
# is not run there.
COMMANDS_CHECK=''
IFS= read -r -d '' COMMANDS_CHECK <<'POWERSHELL' || true
. $env:CHECK_PROFILE
function winget { "winget $args" }
$updates = @{ 'Update-OhMyPosh' = 'JanDeDobbeleer.OhMyPosh' }
function oh-my-posh { }
$problems = @(
    foreach ($update in $updates.GetEnumerator()) {
        $output = "$(& $update.Key)"
        if ($output -notlike "winget upgrade --id $($update.Value) --exact --source winget *") {
            "$($update.Key) ran: $output"
        }
    }
    $v = $PSVersionTable.PSVersion
    $output = "$(pwsh-version)"
    if ($output -ne "PowerShell $v from $PSHOME") { "pwsh-version printed: $output" }
    $same = "$($v.Major).$($v.Minor).$($v.Patch).0"
    $patch = "$($v.Major).$($v.Minor).$($v.Patch + 1).0"
    $next = "$($v.Major).$($v.Minor + 1).0.0"
    function winget { if ($args[0] -eq 'show') { 'Found PowerShell'; 'Version'; '-------'; $listed } else { $global:LASTEXITCODE = 0; "winget $args" } }
    function Get-PowerShellInstaller { $installer }
    function Get-PackagedPowerShell { $package }
    function Get-MsiPowerShellVersion { $msi }
    function Show-PackagedVersion { $next -replace '\.0$' }
    foreach ($case in @(
            @{ Name = 'up to date'; Listed = $same; To = 'minor'; Installer = 'wix'; Like = '*is the newest * release.' }
            @{ Name = 'an MSI patch'; Listed = $next, $patch, $same; To = 'minor'; Installer = 'wix'; Like = "winget install --id Microsoft.PowerShell --exact --source winget --version $patch --installer-type wix *update-pwsh major*" }
            @{ Name = 'a package patch'; Listed = $patch, $same; To = 'minor'; Installer = 'msix'; Like = "*--version $patch --installer-type msix *" }
            @{ Name = 'a patch winget cannot install'; Listed = $patch, $same; To = 'minor'; Installer = $null; Like = '*winget did not install*' }
            @{ Name = 'a newer line'; Listed = $next, $same; To = 'minor'; Installer = 'wix'; Like = '*is the newest * release.*update-pwsh major*' }
            @{ Name = 'major'; Listed = $next, $same; To = 'major'; Installer = 'wix'; Like = "*--version $next --installer-type msix *" }
            @{ Name = 'major, already packaged'; Listed = $next, $same; To = 'major'; Installer = 'wix'; Package = 'Show-PackagedVersion'; Msi = $same; Like = 'PowerShell * is installed beside *To use it, *winget uninstall --name "PowerShell 7"' }
            @{ Name = 'major, packaged, with an older MSI'; Listed = $same; To = 'major'; Installer = 'msix'; Msi = '1.2.3.0'; Like = '*is the newest release.*PowerShell 1.2.3 is still installed*winget uninstall --name "PowerShell 7"' }
            @{ Name = 'packaged, with an older MSI'; Listed = $same; To = 'minor'; Installer = 'msix'; Msi = '1.2.3.0'; Like = '*is the newest * release.*PowerShell 1.2.3 is still installed*winget uninstall --name "PowerShell 7"' }
            @{ Name = 'packaged, without an MSI'; Listed = $same; To = 'minor'; Installer = 'msix'; Like = '*is the newest * release.' }
            @{ Name = 'major, newest'; Listed = $same; To = 'major'; Installer = 'wix'; Like = '*is the newest release.' }
            @{ Name = 'no versions'; Listed = @(); To = 'minor'; Installer = 'wix'; Like = '*winget listed no*' }
        )) {
        $listed, $installer, $package = $case.Listed, $case.Installer, $case.Package
        $msi = if ($case.Msi) { [version]$case.Msi }
        $output = "$(Update-PowerShell $case.To 3>&1)"
        if ($output -notlike $case.Like) { "Update-PowerShell, $($case.Name), printed: $output" }
    }
    function uv { "uv $args" }
    foreach ($case in @(
            @{ Source = 'C:/home/.local/bin/uv.exe'; Like = 'uv self update' }
            @{ Source = 'C:/home/AppData/Local/Microsoft/WinGet/Links/uv.exe'; Like = 'winget upgrade --id astral-sh.uv --exact *' }
        )) {
        function Get-Command { [pscustomobject]@{ Source = $case.Source } }
        $output = "$(Update-Uv)"
        if ($output -notlike $case.Like) { "Update-Uv, for $($case.Source), ran: $output" }
    }
    Remove-Item Function:Get-Command
    if (-not $IsWindows) {
        $env:GITHUB_TOKEN = 'old'
        function Read-Host { [securestring]::new() }
        $null = Set-GitHubToken 3>$null
        if ($env:GITHUB_TOKEN -ne 'old') { 'Set-GitHubToken changed GITHUB_TOKEN on an empty answer' }
        function Read-Host { ConvertTo-SecureString ' new ' -AsPlainText -Force }
        $null = Set-GitHubToken
        if ($env:GITHUB_TOKEN -ne 'new') { 'Set-GitHubToken did not save the trimmed answer' }
        $null = Set-GitHubToken -Remove
        if ($env:GITHUB_TOKEN) { 'Set-GitHubToken -Remove left GITHUB_TOKEN set' }
    }
)
$problems
if ($problems) { exit 1 }
POWERSHELL
readonly COMMANDS_CHECK
# TOOLCHAIN_CHECK dot-sources CHECK_PROFILE in a home holding stand-ins for a .NET SDK and a Go toolchain from the
# installers, and prints each way the PATH and environment differ from what dotnet.ps1 and golang.ps1 promise. The
# stand-in go.exe is empty, so on Windows it also shows that a go that does not run leaves the profile silent.
TOOLCHAIN_CHECK=''
IFS= read -r -d '' TOOLCHAIN_CHECK <<'POWERSHELL' || true
. $env:CHECK_PROFILE
$entries = @($env:PATH -split [System.IO.Path]::PathSeparator)
$dotnet = Join-Path $HOME '.dotnet'
$goBin = Join-Path $HOME '.local/share/go/bin'
$problems = @(
    if ((@($entries | Select-Object -First 2) -join '|') -ne "$goBin|$dotnet") {
        "PATH does not start with $goBin and $dotnet`: $env:PATH"
    }
    if ($entries -notcontains (Join-Path $dotnet 'tools')) { "PATH lacks $(Join-Path $dotnet 'tools')" }
    if ($entries -notcontains (Join-Path $HOME '.local/bin')) { "PATH lacks $(Join-Path $HOME '.local/bin')" }
    if ($env:DOTNET_ROOT -ne $dotnet) { "DOTNET_ROOT is '$env:DOTNET_ROOT', not $dotnet" }
    if ($env:DOTNET_CLI_TELEMETRY_OPTOUT -ne '1' -or $env:DOTNET_NOLOGO -ne '1') {
        '.NET telemetry or its first-run banner is on'
    }
)
$problems
if ($problems) { exit 1 }
POWERSHELL
readonly TOOLCHAIN_CHECK
# GO_SETTINGS_CHECK dot-sources CHECK_PROFILE in a home whose Go settings file holds a GOPATH and whose telemetry is
# off, with a go that would leave a file behind if it ran, and prints each way golang.ps1 misreads them.
GO_SETTINGS_CHECK=''
IFS= read -r -d '' GO_SETTINGS_CHECK <<'POWERSHELL' || true
$separator = [System.IO.Path]::PathSeparator
$saved = Join-Path $HOME 'saved'
$null = New-Item -ItemType Directory -Force (Join-Path $env:APPDATA 'go/telemetry')
Set-Content -LiteralPath (Join-Path $env:APPDATA 'go/env') "GOFLAGS=-x=y`nGOPATH=$saved${separator}other"
Set-Content -LiteralPath (Join-Path $env:APPDATA 'go/telemetry/mode') 'off 2026-01-01'
$ran = Join-Path $HOME 'go-ran'
function go { Set-Content -LiteralPath $ran 1 }
function Get-Command { $true }
$snippet = Join-Path $HOME '.config/powershell/profile.d/golang.ps1'
$path = $env:PATH
$problems = @(
    foreach ($case in @(
            @{ Name = 'the saved GOPATH'; Entry = Join-Path $saved 'bin' }
            @{ Name = 'GOPATH'; Set = @{ GOPATH = Join-Path $HOME 'set' }; Entry = Join-Path $HOME 'set/bin' }
            @{ Name = 'GOBIN'; Set = @{ GOBIN = Join-Path $HOME 'gobin' }; Entry = Join-Path $HOME 'gobin' }
            @{ Name = 'the default, with GOENV=off'; Set = @{ GOENV = 'off' }; Entry = Join-Path $HOME 'go/bin' }
        )) {
        $env:PATH = $path
        foreach ($name in 'GOPATH', 'GOBIN', 'GOENV') { Set-Item "Env:$name" $case.Set.$name }
        . $snippet
        $entries = $env:PATH -split $separator | ForEach-Object { $_ -replace '\\', '/' }
        if ($entries -notcontains ($case.Entry -replace '\\', '/')) { "golang.ps1 missed $($case.Name): $env:PATH" }
    }
    if (Test-Path -LiteralPath $ran) { 'golang.ps1 ran go although telemetry is off' }
    Remove-Item -LiteralPath (Join-Path $env:APPDATA 'go/telemetry/mode')
    . $snippet
    if (-not (Test-Path -LiteralPath $ran)) { 'golang.ps1 left telemetry on' }
)
$problems
if ($problems) { exit 1 }
POWERSHELL
readonly GO_SETTINGS_CHECK
# COMPLETION_CHECK dot-sources homeskillet.ps1 and python.ps1 with stand-ins for PSReadLine and the commands, and prints
# each way a completion, loaded on the first Tab, fails.
COMPLETION_CHECK=''
IFS= read -r -d '' COMPLETION_CHECK <<'POWERSHELL' || true
$global:asked = @{}
function Get-Module { $true }
function Get-Command { $true }
function Write-Completion([string]$Name) {
    $global:asked[$Name]++
    $global:LASTEXITCODE = 0
    # A later Tab still needs the function, as the scripts kubectl and gh write do.
    "function Get-$($Name)Word { '$Name-one', '$Name-two' }"
    "Register-ArgumentCompleter -Native -CommandName $Name -ScriptBlock { Get-$($Name)Word }"
}
function homeskillet { Write-Completion homeskillet }
function uv { Write-Completion uv }
function uvx { Write-Completion uvx }
function broken { $global:LASTEXITCODE = 1; 'throw "a failed generator ran"' }
function git {
    switch -Wildcard ("$args") {
        '--list-cmds=parseopt' { 'commit checkout'; break }
        '--list-cmds=*' { 'checkout', 'cherry', 'commit', 'co' }
        'config --get alias.co' { 'checkout' }
        'for-each-ref *' { 'feature/one', 'main' }
        'commit --git-completion-helper' { '--amend --all --' }
        default { if ("$args" -notlike 'config *') { $global:asked["git $args"]++ } }
    }
}
foreach ($snippet in '00-completion', 'git', 'homeskillet', 'python') { . (Join-Path $HOME ".config/powershell/profile.d/$snippet.ps1") }
$problems = @(
    if ($asked.Count -ne 0) { "these ran at startup: $($asked.Keys)" }
    foreach ($name in 'homeskillet', 'uv', 'uvx') {
        foreach ($try in 'first', 'second') {
            $line = "Get-Date; $name s"
            $found = [System.Management.Automation.CommandCompletion]::CompleteInput($line, $line.Length, $null).CompletionMatches.CompletionText
            if ("$found" -ne "$name-one $name-two") { "$name, the $try Tab offered: $found" }
        }
        if ($asked[$name] -ne 1) { "the $name completion was loaded $($asked[$name]) times" }
    }
    Register-LazyCompletion broken { broken }
    foreach ($case in @(
            @('broken zz', ''), @('git ch', 'checkout cherry'), @('git checkout fe', 'feature/one'), @('git co ma', 'main'),
            @('git commit --a', '--all --amend'), @('git cherry --zz', '')
        )) {
        $found = [System.Management.Automation.CommandCompletion]::CompleteInput($case[0], $case[0].Length, $null).CompletionMatches.CompletionText
        if ("$found" -ne $case[1]) { "'$($case[0])' offered: $found" }
    }
    if ($asked.Keys -like 'git *') { "completing git ran: $($asked.Keys -like 'git *')" }
)
$problems
if ($problems) { exit 1 }
POWERSHELL
readonly COMPLETION_CHECK
# DOTNET_DIR_CHECK dot-sources CHECK_PROFILE and prints the PATH and DOTNET_ROOT unless dotnet.ps1 used the SDK in
# DOTNET_INSTALL_DIR.
DOTNET_DIR_CHECK=''
IFS= read -r -d '' DOTNET_DIR_CHECK <<'POWERSHELL' || true
. $env:CHECK_PROFILE
if ($env:DOTNET_ROOT -ne $env:DOTNET_INSTALL_DIR -or
    ($env:PATH -split [System.IO.Path]::PathSeparator) -notcontains $env:DOTNET_INSTALL_DIR) {
    "DOTNET_ROOT is '$env:DOTNET_ROOT' and PATH is $env:PATH"
    exit 1
}
POWERSHELL
readonly DOTNET_DIR_CHECK
# JSON_CHECK prints each file in JSON_FILES, one per line, that is not valid JSON.
JSON_CHECK=''
IFS= read -r -d '' JSON_CHECK <<'POWERSHELL' || true
$failed = $false
foreach ($path in $env:JSON_FILES -split "`n") {
    if (-not $path) { continue }
    if (-not (Test-Json -Json (Get-Content -LiteralPath $path -Raw) -ErrorAction SilentlyContinue)) {
        "{0}: not valid JSON" -f $path
        $failed = $true
    }
}
if ($failed) { exit 1 }
POWERSHELL
readonly JSON_CHECK
# PACKAGE_IDS prints the ID of every package the packages.psd1 in CHECK_PACKAGES lists.
PACKAGE_IDS=''
IFS= read -r -d '' PACKAGE_IDS <<'POWERSHELL' || true
(Import-PowerShellDataFile -LiteralPath $env:CHECK_PACKAGES).WingetPackages.Id
POWERSHELL
readonly PACKAGE_IDS
# WINGET_STANDIN stands in for winget when install-packages.ps1 runs. `export` writes the IDs in CHECK_WINGET_INSTALLED
# as installed, in the shape of winget's export file. `install` prints a line naming the package after --id, and exits
# with the status CHECK_WINGET_STATUS, in ID=STATUS lines, gives it.
WINGET_STANDIN=''
IFS= read -r -d '' WINGET_STANDIN <<'POWERSHELL' || true
if ($args[0] -eq 'export') {
    $packages = @($env:CHECK_WINGET_INSTALLED -split ' ' | ForEach-Object { @{ PackageIdentifier = $_ } })
    @{ Sources = @(@{ Packages = $packages }) } | ConvertTo-Json -Depth 4 |
        Set-Content -LiteralPath $args[[array]::IndexOf($args, '--output') + 1]
    exit 0
}
$id = $args[[array]::IndexOf($args, '--id') + 1]
"winget output for $id"
exit [int](ConvertFrom-StringData $env:CHECK_WINGET_STATUS)[$id]
POWERSHELL
readonly WINGET_STANDIN
# The stand-in's packages and statuses: installed or upgraded (0), already current (0x8A15002B), already installed
# (0x8A150061), not upgradable by winget (0x8A150114), and an installer that failed (0x8A150006). All but the first and
# the already-installed one are installed already.
readonly WINGET_STATUS='Example.New=0
Example.Upgraded=0
Example.Current=-1978335189
Example.Kept=-1978335135
Example.SelfUpdating=-1978334956
Example.Broken=-1978335226'
readonly WINGET_INSTALLED='Example.Upgraded Example.Current Example.SelfUpdating Example.Broken'
# WSL_STATE_CHECK dot-sources the enable-wsl.ps1 in CHECK_HELPER, which then only defines its functions, and prints each
# case where Get-WslState decides wrongly. Each case gives whether the package runs, the Virtual Machine Platform and
# WSL features ($null when Windows does not say), whether a restart is pending, and the expected state.
WSL_STATE_CHECK=''
IFS= read -r -d '' WSL_STATE_CHECK <<'POWERSHELL' || true
. $env:CHECK_HELPER
$cases = @(
    @($true, $true, $true, $false, 'on'),
    @($true, $null, $null, $false, 'on'),
    @($true, $true, $true, $true, 'on'),
    @($true, $false, $true, $false, 'off'),
    @($true, $false, $true, $true, 'restart'),
    @($false, $true, $null, $true, 'restart'),
    @($false, $null, $true, $true, 'restart'),
    @($false, $null, $null, $true, 'off'),
    @($false, $false, $false, $false, 'off')
)
$problems = @(
    foreach ($case in $cases) {
        $state = Get-WslState -Package $case[0] -Platform $case[1] -Subsystem $case[2] -RestartPending $case[3]
        if ($state -ne $case[4]) {
            "Get-WslState package=$($case[0]) platform=$($case[1]) subsystem=$($case[2]) restart=$($case[3]) is $state, not $($case[4])"
        }
    }
)
$problems
if ($problems) { exit 1 }
POWERSHELL
readonly WSL_STATE_CHECK
# DOTNET_CHECK dot-sources the install-dotnet.ps1 in CHECK_HELPER, which then only defines its functions, and prints
# each way they misread a release list in Microsoft's shape, or the .NET directory CHECK_DIR, which holds sdk/10.0.403
# and shared/Microsoft.NETCore.App/10.0.7.
DOTNET_CHECK=''
IFS= read -r -d '' DOTNET_CHECK <<'POWERSHELL' || true
. $env:CHECK_HELPER
$metadata = @'
{"releases": [
  {"sdk": {"version": "10.0.403", "files": [{"hash": "aa"}]},
   "sdks": [{"version": "10.0.403", "files": [{"hash": "aa"}, {"hash": "bb"}]},
            {"version": "10.0.300", "files": [{"hash": "dd"}]}],
   "runtime": {"version": "10.0.7", "files": [{"hash": "cc"}]},
   "aspnetcore-runtime": null}
]}
'@ | ConvertFrom-Json
$problems = @(
    $hashes = (@(Get-PublishedHash -Metadata $metadata -Version '10.0.403', '10.0.7') | Sort-Object -Unique) -join ','
    if ($hashes -ne 'aa,bb,cc') { "Get-PublishedHash for 10.0.403 and 10.0.7 printed $hashes, not aa,bb,cc" }
    if (@(Get-PublishedHash -Metadata $metadata -Version '9.0.100').Count) {
        'Get-PublishedHash printed hashes for a version the list does not have'
    }
    $found = (@(Get-InstalledVersion $env:CHECK_DIR) | Sort-Object) -join ','
    if ($found -ne 'Microsoft.NETCore.App/10.0.7,sdk/10.0.403') { "Get-InstalledVersion found $found" }
    if (@(Get-InstalledVersion (Join-Path $env:CHECK_DIR 'missing')).Count) {
        'Get-InstalledVersion found versions in a directory that does not exist'
    }
)
$problems
if ($problems) { exit 1 }
POWERSHELL
readonly DOTNET_CHECK
# MANIFEST_CHECK prints each way the manifests in CHECK_REPO break the rules AGENTS.md gives them: each declares only
# Windows and lists no files, no step name is in both, each dotfiles.json step creates a file, every step says how setup
# knows it is done (creates, provides, or inputs), and every file under home/ that a step runs or passes exists, as does
# each input, which is under home/. A WSL step names "linux" alone in its own platforms, starts its name with wsl-, and
# uses files under home/wsl alone; every other step takes the Windows default and uses none of them.
MANIFEST_CHECK=''
IFS= read -r -d '' MANIFEST_CHECK <<'POWERSHELL' || true
$names = @()
$problems = @(
    foreach ($file in 'bootstrap.json', 'dotfiles.json') {
        $manifest = Get-Content -LiteralPath (Join-Path $env:CHECK_REPO $file) -Raw | ConvertFrom-Json
        if ((@($manifest.platforms) -join ',') -ne 'windows') { "$file does not declare platforms [""windows""] alone" }
        if ($manifest.PSObject.Properties.Name -contains 'files') { "$file lists files; every file under home/ is linked" }
        foreach ($step in @($manifest.setup)) {
            if ($names -contains $step.name) { "$file lists the $($step.name) step, which is listed already" }
            $names += $step.name
            if ($file -eq 'dotfiles.json' -and -not $step.creates) { "dotfiles.json's $($step.name) step creates no file" }
            if (-not ($step.creates -or $step.provides -or $step.inputs)) {
                "the $($step.name) step has no creates, provides, or inputs, so setup offers it every run"
            }
            $own = @($step.platforms) -join ','
            $wsl = $own -eq 'linux'
            if ($own -and -not $wsl) { "the $($step.name) step's platforms are $own, not linux alone" }
            if ($wsl -ne ($step.name -like 'wsl-*')) { "the $($step.name) step's name does not say whether it is for WSL" }
            $inputs = @($step.inputs | Where-Object { $null -ne $_ })
            foreach ($path in $inputs) {
                if ($path -notlike 'home/*') { "the $($step.name) step's input $path is not under home/" }
            }
            foreach ($word in @($step.run | ForEach-Object { $_ }) + $inputs) {
                if ($word -like 'home/*' -and -not (Test-Path -LiteralPath (Join-Path $env:CHECK_REPO $word) -PathType Leaf)) {
                    "the $($step.name) step uses $word, which does not exist"
                }
                if ($word -like 'home/*' -and ($word -like 'home/wsl/*') -ne $wsl) {
                    "the $($step.name) step is for $(if ($wsl) { 'WSL' } else { 'Windows' }) but uses $word"
                }
            }
        }
    }
)
$problems
if ($problems) { exit 1 }
POWERSHELL
readonly MANIFEST_CHECK
readonly HELPERS="$REPO/home/.local/share/helpers/pwsh"
# The WSL distribution's home, which homeskillet links there and never on Windows, and its bash helpers.
readonly WSL_HOME="$REPO/home/wsl"
readonly WSL_HELPERS="$WSL_HOME/.local/share/helpers/sh"
# The files in home/wsl that differ from dotfiles-linux's home/ on purpose; every other file there is a copy of
# dotfiles-linux's, byte for byte.
readonly -a WSL_OWN=(.bash_profile .bashrc.d/00-windows-path.sh .bashrc.d/zz-windows-path.sh)
readonly PACKAGES="$REPO/home/.config/winget/packages.psd1"
# The oldest homeskillet the README supports: the first release with check, bootstrap.json, inputs, {documents}, and
# home/wsl.
readonly MANAGER_MINIMUM=0.2.0
PWSH=''
HELPER_OUTPUT=''
HELPER_STATUS=0
MANAGER=''
MANAGER_OUTPUT=''
TEST_ROOT=''

# usage prints how to run the checks.
usage() {
    printf 'Usage: bash tests/check.sh [MANAGER]\n'
    printf 'Runs the PowerShell checks; with a homeskillet binary as MANAGER, also\n'
    printf 'links, checks, and unlinks every file under home/ in a temporary home.\n'
}

# die prints an error message and exits with status 2.
die() {
    printf 'check.sh: %s\n' "$1" >&2
    exit 2
}

# pass prints a success message for the given test name.
pass() {
    printf 'ok   %s\n' "$1"
}

# skip reports a check that cannot run here, such as one needing an absent tool.
skip() {
    printf 'skip %s: %s\n' "$1" "$2"
}

# fail prints a failure message for the given test name and reason, then exits.
fail() {
    printf 'FAIL %s: %s\n' "$1" "$2" >&2
    exit 1
}

# cleanup removes the temporary test root directory if it exists.
cleanup() {
    if [[ -n $TEST_ROOT && -d $TEST_ROOT ]]; then
        rm -rf -- "$TEST_ROOT"
    fi
}

# setup checks the required commands and creates a temporary test root.
setup() {
    local cmd
    for cmd in cut find grep ls mktemp readlink; do
        command -v "$cmd" >/dev/null || die "missing required command: $cmd"
    done
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    TEST_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-check.XXXXXX")
    # The pwsh checks run it by its path, since some give it an empty PATH.
    PWSH=$(command -v pwsh) || PWSH=''
}

# native_path PATH prints PATH as pwsh can open it: on Git Bash for Windows, a Windows path, since Git Bash converts
# single path arguments for Windows programs but not paths inside a list; elsewhere, PATH unchanged.
native_path() {
    if command -v cygpath >/dev/null; then
        cygpath -m -- "$1"
    else
        printf '%s\n' "$1"
    fi
}

# new_home prints a new empty directory to use as HOME.
new_home() {
    mktemp -d "$TEST_ROOT/home.XXXXXX"
}

# new_home_copy prints a new home holding a copy of home/ and the profile stub.
new_home_copy() {
    local home
    home=$(new_home)
    cp -R "$REPO/home/." "$home/"
    install_stub "$home"
    printf '%s\n' "$home"
}

# manage HOME COMMAND [OPTION...]
# Runs a manager command for this repository against HOME, acting for Windows, or for MANAGER_PLATFORM when that is set,
# and keeps its output in MANAGER_OUTPUT; a nonzero exit fails with that output.
manage() {
    local home=$1 command=$2 status=0
    shift 2
    MANAGER_OUTPUT=$("$MANAGER" "$command" --repo "$REPO" --home "$home" \
        --platform "${MANAGER_PLATFORM:-windows}" "$@" 2>&1) || status=$?
    if [[ $status -ne 0 ]]; then
        fail "homeskillet $command${*:+ $*}" "exit status $status: $MANAGER_OUTPUT"
    fi
}

# check_powershell parses and lints every PowerShell file in the repository and requires it to be ASCII (see
# scripts/check-powershell.sh).
check_powershell() {
    local path output status=0
    local -a files=()
    while IFS= read -r -d '' path; do
        files+=("$(native_path "$path")")
    done < <(find "$REPO" -name .git -prune -o -type f \( -name '*.ps1' -o -name '*.psm1' -o -name '*.psd1' \) -print0)
    [[ ${#files[@]} -gt 0 ]] || fail "PowerShell" "no PowerShell files found"
    output=$(bash "$REPO/scripts/check-powershell.sh" "${files[@]}" 2>&1) || status=$?
    case $status in
        0) pass "PowerShell files are ASCII, parse, and pass PSScriptAnalyzer" ;;
        3) skip "PowerShell syntax" "pwsh is not installed; the files are ASCII" ;;
        4) skip "PSScriptAnalyzer" "it is not installed; the PowerShell files are ASCII and parse" ;;
        *) fail "PowerShell" "$output" ;;
    esac
}

# run_helper HOME NAME [ARGUMENT...]
# Runs the helper NAME with HOME as the home, keeping its output in HELPER_OUTPUT and its exit status in HELPER_STATUS.
# XDG_CONFIG_HOME, which init-scoop-config.ps1 follows, is CHECK_CONFIG_HOME, empty unless the caller sets it, which
# counts as unset; a session's own, as GitHub's runners set, would lead outside the test home. On Linux and macOS, pwsh
# keeps its own cache and modules in XDG_CACHE_HOME and XDG_DATA_HOME, or else under HOME, so they point into the test
# root, and HOME holds only what the helper writes.
run_helper() {
    local home=$1 name=$2
    shift 2
    HELPER_STATUS=0
    HELPER_OUTPUT=$(HOME=$home XDG_CONFIG_HOME=${CHECK_CONFIG_HOME-} \
        XDG_CACHE_HOME=$TEST_ROOT/pwsh/cache XDG_DATA_HOME=$TEST_ROOT/pwsh/data \
        "$PWSH" -NoLogo -NoProfile -NonInteractive -File "$HELPERS/$name" "$@" 2>&1) ||
        HELPER_STATUS=$?
}

# install_stub HOME writes the profile stub into HOME with init-profile.ps1, as the profile setup step does, and fails
# if it cannot.
install_stub() {
    run_helper "$1" init-profile.ps1 -Path "$(native_path "$1/$STUB")"
    [[ $HELPER_STATUS -eq 0 && -f $1/$STUB ]] ||
        fail "init-profile.ps1" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
}

# load_profile HOME EMPTY_PATH [CHECK] runs CHECK, PROFILE_CHECK by default, on the profile stub in HOME, which loads
# the profile, in a new pwsh with HOME as the home and EMPTY_PATH as PATH, so no real tool runs, printing the problems
# it finds and failing if any. pwsh's $HOME comes from USERPROFILE on Windows and from HOME elsewhere. On Windows the
# profile adds the saved PATH, so real tools can run; APPDATA and LOCALAPPDATA point into HOME too, so what they save,
# such as golang.ps1's `go telemetry off`, never changes the real settings. Your own values for what the profile
# defaults or reads would win, so they are unset.
load_profile() (
    unset DO_NOT_TRACK DOTNET_CLI_TELEMETRY_OPTOUT DOTNET_NOLOGO DOTNET_ROOT GOBIN GOENV GOPATH
    HOME=$1 USERPROFILE=$(native_path "$1") PATH=$2 CHECK_PROFILE=$(native_path "$1/$STUB") \
        APPDATA=$(native_path "$1/AppData/Roaming") LOCALAPPDATA=$(native_path "$1/AppData/Local") \
        CHECK_COMMANDS="${PROFILE_COMMANDS[*]}" \
        "$PWSH" -NoLogo -NoProfile -NonInteractive -Command "${3:-$PROFILE_CHECK}" 2>&1
)

# check_profile loads the profile, through its stub, in a new pwsh whose home holds a copy of home/, with its snippets,
# and whose PATH is an empty directory, as on a machine without the tools they use. It requires the profile to print
# nothing, leave no variables behind, and define its documented commands, before and after init-local.ps1 adds the
# starter local.ps1.
check_profile() {
    local home empty output status=0
    if [[ -z $PWSH ]]; then
        skip "profile" "pwsh is not installed"
        return
    fi
    home=$(new_home)
    empty=$(new_home)
    cp -R "$REPO/home/." "$home/"
    install_stub "$home"
    output=$(load_profile "$home" "$empty") || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "profile" "exit status $status: $output"
    run_helper "$home" init-local.ps1
    [[ $HELPER_STATUS -eq 0 ]] || fail "profile, init-local.ps1" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    output=$(load_profile "$home" "$empty") || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "profile with local.ps1" "exit status $status: $output"
    pass "the profile stub loads the profile and its snippets silently without their tools, defining their commands"
}

# check_psreadline runs 00-psreadline.ps1 against stand-ins (see PSREADLINE_CHECK), in a home holding a copy of home/
# and with an empty PATH.
check_psreadline() {
    local home empty output status=0
    if [[ -z $PWSH ]]; then
        skip "PSReadLine" "pwsh is not installed"
        return
    fi
    home=$(new_home)
    empty=$(new_home)
    cp -R "$REPO/home/." "$home/"
    output=$(load_profile "$home" "$empty" "$PSREADLINE_CHECK") || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "PSReadLine" "exit status $status: $output"
    pass "00-psreadline.ps1 saves each command to the history as it runs"
}

# check_completion runs the snippets that load a completion on the first Tab against stand-ins (see COMPLETION_CHECK).
check_completion() {
    local output status=0
    if [[ -z $PWSH ]]; then
        skip "completion" "pwsh is not installed"
        return
    fi
    output=$(load_profile "$(new_home_copy)" "$(new_home)" "$COMPLETION_CHECK") || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "completion" "exit status $status: $output"
    pass "completions load on the first Tab, once each, and git completes commands, options, and branches"
}

# check_commands runs the profile's commands against stand-ins (see COMMANDS_CHECK), in a home holding a copy of home/
# and with an empty PATH.
check_commands() {
    local home empty output status=0
    if [[ -z $PWSH ]]; then
        skip "commands" "pwsh is not installed"
        return
    fi
    home=$(new_home)
    empty=$(new_home)
    cp -R "$REPO/home/." "$home/"
    install_stub "$home"
    output=$(load_profile "$home" "$empty" "$COMMANDS_CHECK") || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "commands" "exit status $status: $output"
    pass "update-omp runs an exact winget upgrade, and update-pwsh compares the running version; off Windows, Set-GitHubToken saves and removes the token"
}

# check_toolchains loads the profile in a home holding stand-ins for what install-dotnet.ps1 and install-go.ps1 install
# (see TOOLCHAIN_CHECK), with an empty PATH.
check_toolchains() {
    local home empty output status=0
    if [[ -z $PWSH ]]; then
        skip "toolchains" "pwsh is not installed"
        return
    fi
    home=$(new_home)
    empty=$(new_home)
    cp -R "$REPO/home/." "$home/"
    install_stub "$home"
    mkdir -p "$home/.dotnet/tools" "$home/.local/share/go/bin" "$home/.local/bin"
    : >"$home/.dotnet/dotnet.exe"
    : >"$home/.local/share/go/bin/go.exe"
    output=$(load_profile "$home" "$empty" "$TOOLCHAIN_CHECK") || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "toolchains" "exit status $status: $output"
    # An SDK installed with DOTNET_INSTALL_DIR is the one dotnet.ps1 uses.
    mkdir -p "$home/sdk"
    : >"$home/sdk/dotnet.exe"
    output=$(DOTNET_INSTALL_DIR=$(native_path "$home/sdk") \
        load_profile "$home" "$empty" "$DOTNET_DIR_CHECK") || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "toolchains, DOTNET_INSTALL_DIR" "exit status $status: $output"
    output=$(load_profile "$(new_home_copy)" "$empty" "$GO_SETTINGS_CHECK") || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "toolchains, Go settings" "exit status $status: $output"
    pass "golang.ps1 reads Go's settings without starting go, and turns telemetry off only while it is on"
    pass "dotnet.ps1 and golang.ps1 put the installers' toolchains first on PATH, quietly"
}

# check_reload uncomments the starter local.ps1's examples, which must all parse, and runs reload in the profile (see
# RELOAD_CHECK) with those that need no other tool, in a home holding a copy of home/, with an empty PATH.
check_reload() {
    local home empty output status=0 file
    if [[ -z $PWSH ]]; then
        skip "reload" "pwsh is not installed"
        return
    fi
    home=$(new_home)
    empty=$(new_home)
    cp -R "$REPO/home/." "$home/"
    install_stub "$home"
    run_helper "$home" init-local.ps1
    [[ $HELPER_STATUS -eq 0 ]] || fail "reload, init-local.ps1" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    file=$home/.config/powershell/profile.d/local.ps1
    sed -E 's/^# (([$]env:|if |function |[A-Z][a-z]+-[A-Z]).*)$/\1/' "$file" >"$home/examples.ps1"
    [[ $(grep -c '^[^#]' "$home/examples.ps1") -ge 6 ]] || fail "local.ps1 examples" "too few to uncomment: $(<"$home/examples.ps1")"
    output=$(CHECK_FILE=$(native_path "$home/examples.ps1") "$PWSH" -NoLogo -NoProfile -NonInteractive -Command "$PARSE_CHECK" 2>&1) ||
        fail "local.ps1 examples" "$output"
    pass "every example in the starter local.ps1 parses once uncommented"
    output=$(sed -E '/starship/!s/^# (([$]env:|if |function ).*)$/\1/' "$file")
    printf '%s\n' "$output" >"$file"
    grep -q '^if (([$]env:PATH' "$file" || fail "reload, local.ps1" "no PATH example to uncomment"
    output=$(load_profile "$home" "$empty" "$RELOAD_CHECK") || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "reload" "exit status $status: $output"
    pass "reload runs the profile again quietly, keeping PATH, key bindings, and one prompt"
}

# check_cd_shortcuts runs cdl and cddl in the profile (see CD_CHECK), in a home holding a copy of home/, with an empty
# PATH.
check_cd_shortcuts() {
    local home empty output status=0
    if [[ -z $PWSH ]]; then
        skip "cdl and cddl" "pwsh is not installed"
        return
    fi
    home=$(new_home)
    empty=$(new_home)
    cp -R "$REPO/home/." "$home/"
    install_stub "$home"
    output=$(load_profile "$home" "$empty" "$CD_CHECK") || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "cdl and cddl" "exit status $status: $output"
    pass "cdl lists the directory it changes to, and cddl goes to the Downloads folder on record"
}

# check_download_retries requires every web request in the helpers to try again when the server answers with an error (see
# RETRY_CHECK). PowerShell does not retry a connection that is refused or cut off.
check_download_retries() {
    local output
    if [[ -z $PWSH ]]; then
        skip "download retries" "pwsh is not installed"
        return
    fi
    output=$(CHECK_DIR=$(native_path "$HELPERS") "$PWSH" -NoLogo -NoProfile -NonInteractive -Command "$RETRY_CHECK" 2>&1) ||
        fail "download retries" "$output"
    pass "every web request in the PowerShell helpers is tried again after a server error"
}

# check_installers checks that the helpers that download or change Windows settings print their usage for -Help, and
# reject bad arguments with status 2 before they download, change, or create anything.
check_installers() {
    local home name call
    local -a words=()
    if [[ -z $PWSH ]]; then
        skip "installers" "pwsh is not installed"
        return
    fi
    home=$(new_home)
    for name in install-go.ps1 install-dotnet.ps1 enable-developer-mode.ps1 enable-wsl.ps1; do
        run_helper "$home" "$name" -Help
        [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'Usage: '* ]] ||
            fail "$name -Help" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    done
    for call in 'install-go.ps1 -Bogus' 'install-go.ps1 1.x' 'install-go.ps1 -Latest 1.26.10' \
        'install-dotnet.ps1 10.x' 'install-dotnet.ps1 10 -Channel 9.0' 'install-dotnet.ps1 -InstallDir' \
        'enable-developer-mode.ps1 -Bogus' 'enable-wsl.ps1 -Bogus' 'enable-wsl.ps1 -Distribution bad!name' \
        'enable-wsl.ps1 -Distribution Debian -NoDistribution' 'init-profile.ps1 stray -DryRun'; do
        read -ra words <<<"$call"
        run_helper "$home" "${words[@]}"
        [[ $HELPER_STATUS -eq 2 && -z $(ls -A "$home") ]] ||
            fail "$call" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    done
    pass "the installers and the Developer Mode and WSL helpers reject bad arguments before changing anything"
}

# expect_linux_go HOME LIST VERSION|MESSAGE [ARGUMENT...] runs install-go.sh --dry-run with HOME as the home and LIST as
# Go's release list, and fails unless it would install VERSION, or, for text that is not a version, prints that text.
expect_linux_go() {
    local home=$1 list=$2 expected=$3 output status=0
    shift 3
    output=$(HOME=$home GO_RELEASE_LIST=$list bash "$WSL_HELPERS/install-go.sh" --dry-run "$@" 2>&1) || status=$?
    if [[ $expected =~ ^go[0-9.]+$ ]]; then
        [[ $status -eq 0 && $output == "Would install $expected from https://go.dev/dl/$expected.linux-"* ]] ||
            fail "install-go.sh --dry-run $*" "expected $expected; exit status $status: $output"
    else
        [[ $status -eq 0 && $output == *"$expected"* ]] ||
            fail "install-go.sh --dry-run $*" "expected '$expected'; exit status $status: $output"
    fi
}

# check_wsl_helpers checks the bash helpers in home/wsl, which the WSL setup steps run there and which run here as on
# any Linux, without installing anything: their usage and arguments, which Go install-go.sh picks from a local release
# list, and what install-packages.sh does against stand-ins for dpkg-query, apt-get, and sudo, whether packages are
# installed, missing with sudo refused, or missing with sudo allowed.
check_wsl_helpers() {
    local home bin list packages helper output status
    local sh_dir=$WSL_HELPERS
    # Root needs no sudo, so the apt checks that expect sudo cannot run as root.
    if [[ $EUID -eq 0 ]]; then
        skip "WSL helpers" "the checks run as root"
        return
    fi
    home=$(new_home)
    bin=$(new_home)
    for helper in install-go.sh install-packages.sh; do
        bash -n "$sh_dir/$helper" || fail "$helper" "it does not parse"
        if grep -q $'\r' "$sh_dir/$helper"; then fail "$helper" "it has CRLF line endings, which bash in WSL rejects"; fi
        output=$(bash "$sh_dir/$helper" --help 2>&1) || fail "$helper --help" "$output"
        [[ $output == Usage:* ]] || fail "$helper --help" "$output"
        status=0
        output=$(bash "$sh_dir/$helper" --bogus 2>&1) || status=$?
        [[ $status -eq 2 ]] || fail "$helper --bogus" "exit status $status: $output"
    done

    list="$TEST_ROOT/go-releases-linux.json"
    go_release_list "$list" go1.26.9 go1.28rc1 go1.27.2 go1.26.10 go1.27.3
    expect_linux_go "$home" "$list" go1.26.10
    expect_linux_go "$home" "$list" go1.27.3 --latest
    expect_linux_go "$home" "$list" go1.27.2 1.27.2
    mkdir -p "$home/.local/share/go/bin"
    printf 'go1.26.10\n' >"$home/.local/share/go/VERSION"
    printf '#!/bin/sh\necho go1.26.10\n' >"$home/.local/share/go/bin/go"
    chmod +x "$home/.local/share/go/bin/go"
    expect_linux_go "$home" "$list" 'go1.26.10 is already installed'
    printf '#!/bin/sh\necho go1.27.3\n' >"$home/.local/share/go/bin/go"
    expect_linux_go "$home" "$list" 'is newer than go1.26.10; left alone'
    expect_linux_go "$home" "$list" go1.26.10 1.26.10
    pass "install-go.sh picks the newest patch of the release before the latest, and leaves a newer Go alone"

    # Stand-ins: dpkg-query reports a package installed when CHECK_DPKG lists it, apt-get logs its arguments and records
    # what it installs there, and sudo runs its command only when CHECK_SUDO is allow.
    cat >"$bin/dpkg-query" <<'SH'
#!/bin/sh
grep -qx "$3" "$CHECK_DPKG" 2>/dev/null || exit 1
printf 'install ok installed'
SH
    cat >"$bin/apt-get" <<'SH'
#!/bin/sh
echo "$*" >>"$CHECK_APT_LOG"
[ "$1" = install ] || exit 0
for p in "$@"; do
    case $p in -* | install) ;; *) echo "$p" >>"$CHECK_DPKG" ;; esac
done
SH
    cat >"$bin/sudo" <<'SH'
#!/bin/sh
[ "$CHECK_SUDO" = allow ] || exit 1
[ "$1" != -n ] || shift
[ "$1" != -v ] || exit 0
exec "$@"
SH
    chmod +x "$bin/dpkg-query" "$bin/apt-get" "$bin/sudo"
    # The core tools the helper and the stand-ins need, for run_apt where this machine has dnf. type -P finds the
    # programs, even true, which is also a builtin.
    if command -v dnf >/dev/null; then
        for helper in bash env grep true; do
            ln -s "$(type -P "$helper")" "$bin/$helper"
        done
    fi
    packages="$home/apt-packages"
    printf '# a comment\n\nmake  # after a name\n' >"$packages"
    printf 'make\n' >"$home/dpkg"
    run_apt "$bin" "$home" "$packages"
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'Every listed package is installed.' && ! -e $home/apt.log ]] ||
        fail "install-packages.sh, installed" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    : >"$home/dpkg"
    run_apt "$bin" "$home" --dry-run "$packages"
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'Would install with apt: make' && ! -e $home/apt.log ]] ||
        fail "install-packages.sh --dry-run" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    CHECK_SUDO=deny run_apt "$bin" "$home" "$packages"
    [[ $HELPER_STATUS -eq 1 && $HELPER_OUTPUT == *'needs sudo'* && ! -e $home/apt.log ]] ||
        fail "install-packages.sh, sudo refused" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    CHECK_SUDO=allow run_apt "$bin" "$home" "$packages"
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'Installed with apt: make' &&
        $(<"$home/apt.log") == *'install -y'*' make'* ]] ||
        fail "install-packages.sh, sudo allowed" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    printf 'Make!\n' >"$packages"
    run_apt "$bin" "$home" "$packages"
    [[ $HELPER_STATUS -eq 1 && $HELPER_OUTPUT == *'not a package name'* ]] ||
        fail "install-packages.sh, bad name" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    pass "install-packages.sh installs only missing packages, and only when sudo can run"
}

# run_apt BIN HOME [ARGUMENT...] runs install-packages.sh with the stand-ins in BIN first on PATH and their state in
# HOME, keeping its output in HELPER_OUTPUT and its exit status in HELPER_STATUS. Its input is empty, so sudo finds no
# terminal to ask for a password at. The helper prefers dnf, so on a machine that has it, PATH is BIN alone.
run_apt() {
    local bin=$1 home=$2 path="$1:$PATH"
    shift 2
    if command -v dnf >/dev/null; then path=$bin; fi
    HELPER_STATUS=0
    HELPER_OUTPUT=$(PATH="$path" CHECK_DPKG="$home/dpkg" CHECK_APT_LOG="$home/apt.log" \
        bash "$WSL_HELPERS/install-packages.sh" "$@" </dev/null 2>&1) ||
        HELPER_STATUS=$?
}

# check_wsl_state checks how enable-wsl.ps1 reads WSL's state (see WSL_STATE_CHECK): on only when the package runs and
# its platform is not off, and waiting for a restart, rather than off, when part of WSL is on and Windows needs one, so
# the helper does not ask to turn WSL on twice.
check_wsl_state() {
    local output status=0
    if [[ -z $PWSH ]]; then
        skip "enable-wsl.ps1 state" "pwsh is not installed"
        return
    fi
    output=$(CHECK_HELPER=$(native_path "$HELPERS/enable-wsl.ps1") \
        "$PWSH" -NoLogo -NoProfile -NonInteractive -Command "$WSL_STATE_CHECK" 2>&1) || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "enable-wsl.ps1 state" "exit status $status: $output"
    pass "enable-wsl.ps1 turns WSL on only when it is off, and asks for a restart when one is pending"
}

# check_dotnet_hash checks the functions install-dotnet.ps1 uses to find what an install added and the SHA-512s
# Microsoft publishes for it (see DOTNET_CHECK), without downloading anything.
check_dotnet_hash() {
    local dir output status=0
    if [[ -z $PWSH ]]; then
        skip "install-dotnet.ps1 checksums" "pwsh is not installed"
        return
    fi
    dir=$(new_home)
    mkdir -p "$dir/sdk/10.0.403" "$dir/shared/Microsoft.NETCore.App/10.0.7"
    output=$(CHECK_HELPER=$(native_path "$HELPERS/install-dotnet.ps1") CHECK_DIR=$(native_path "$dir") \
        "$PWSH" -NoLogo -NoProfile -NonInteractive -Command "$DOTNET_CHECK" 2>&1) || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "install-dotnet.ps1 checksums" "exit status $status: $output"
    pass "install-dotnet.ps1 finds what an install added and the SHA-512s Microsoft publishes for it"
}

# go_release_list FILE VERSION... writes a release list in go.dev's JSON form to FILE: each VERSION, stable unless it is
# a release candidate, with a Windows zip for every CPU Go builds for.
go_release_list() {
    local file=$1 version arch stable release_sep='' file_sep
    shift
    {
        printf '['
        for version in "$@"; do
            stable=true
            [[ $version != *rc* ]] || stable=false
            printf '%s{"version": "%s", "stable": %s, "files": [' "$release_sep" "$version" "$stable"
            file_sep=''
            for arch in amd64 arm64 386; do
                printf '%s{"filename": "%s.windows-%s.zip", "os": "windows", "arch": "%s", "kind": "archive", "sha256": "%064d"}' \
                    "$file_sep" "$version" "$arch" "$arch" 0
                file_sep=', '
                printf '%s{"filename": "%s.linux-%s.tar.gz", "os": "linux", "arch": "%s", "kind": "archive", "sha256": "%064d"}' \
                    "$file_sep" "$version" "$arch" "$arch" 0
            done
            printf ']}'
            release_sep=', '
        done
        printf ']\n'
    } >"$file"
}

# expect_go HOME LIST VERSION [ARGUMENT...] runs install-go.ps1 -DryRun with HOME as the home and LIST as Go's release
# list, and fails unless it would install VERSION.
expect_go() {
    local home=$1 list=$2 version=$3
    shift 3
    GO_RELEASE_LIST=$(native_path "$list") run_helper "$home" install-go.ps1 -DryRun "$@"
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == "Would install $version from https://go.dev/dl/$version.windows-"* ]] ||
        fail "install-go.ps1 -DryRun $*" "expected $version; exit status $HELPER_STATUS: $HELPER_OUTPUT"
}

# check_go_versions checks which Go install-go.ps1 picks, from a local release list out of version order and with a
# release candidate: by default the newest patch of the release before the latest, with -Latest or --latest the newest
# patch of the latest, or the version given. A rerun leaves a toolchain already at that version alone, and moves to a
# newer patch once the list has one.
check_go_versions() {
    local home list
    if [[ -z $PWSH ]]; then
        skip "install-go.ps1 versions" "pwsh is not installed"
        return
    fi
    home=$(new_home)
    list="$TEST_ROOT/go-releases.json"
    go_release_list "$list" go1.26.9 go1.28rc1 go1.27.2 go1.26.10 go1.27.3
    expect_go "$home" "$list" go1.26.10
    expect_go "$home" "$list" go1.27.3 -Latest
    expect_go "$home" "$list" go1.27.3 --latest
    expect_go "$home" "$list" go1.27.2 1.27.2

    mkdir -p "$home/.local/share/go/bin"
    printf 'go1.26.10\ntime 2026-01-01T00:00:00Z\n' >"$home/.local/share/go/VERSION"
    : >"$home/.local/share/go/bin/go.exe"
    GO_RELEASE_LIST=$(native_path "$list") run_helper "$home" install-go.ps1
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'go1.26.10 is already installed'* ]] ||
        fail "install-go.ps1, installed" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    go_release_list "$list" go1.26.9 go1.28rc1 go1.27.2 go1.26.10 go1.27.3 go1.26.11
    expect_go "$home" "$list" go1.26.11

    # A newer toolchain, as from -Latest, stays unless a version is given.
    printf 'go1.27.3\n' >"$home/.local/share/go/VERSION"
    GO_RELEASE_LIST=$(native_path "$list") run_helper "$home" install-go.ps1
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'go1.27.3 in '*'is newer than go1.26.11'* ]] ||
        fail "install-go.ps1, newer installed" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    expect_go "$home" "$list" go1.26.11 1.26.11
    pass "install-go.ps1 picks the newest patch of the release before the latest, or the latest with --latest"
}

# check_init_helper HOME NAME FILE [ARGUMENT...] checks a helper that creates FILE, relative to HOME, once, giving it
# each ARGUMENT on every run: a dry run and a bad argument create nothing, a run creates it, the next leaves it alone,
# and -Force backs it up before replacing it.
check_init_helper() {
    local home=$1 name=$2 file=$3
    local -a backups=()
    shift 3
    run_helper "$home" "$name" -DryRun "$@"
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'Would create '* && ! -e $home/$file ]] ||
        fail "$name -DryRun" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    run_helper "$home" "$name" -Bogus "$@"
    [[ $HELPER_STATUS -eq 2 && ! -e $home/$file ]] ||
        fail "$name, usage" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    run_helper "$home" "$name" "$@"
    # A final newline: $(...) drops it, so the last byte reads as empty.
    [[ $HELPER_STATUS -eq 0 && -f $home/$file && -z $(tail -c 1 "$home/$file") ]] ||
        fail "$name, create" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    run_helper "$home" "$name" "$@"
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == *'leaving it unchanged'* ]] ||
        fail "$name, existing file" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    run_helper "$home" "$name" -Force "$@"
    backups=("$home/$file".bak.*)
    [[ $HELPER_STATUS -eq 0 && -f $home/$file && ${#backups[@]} -eq 1 && -f ${backups[0]} ]] ||
        fail "$name -Force" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    pass "$name creates $file once, and -Force backs it up first"
}

# check_helper_headers checks that every PowerShell helper has the same parts: a header naming its author, usage, and
# exit status, then Stop-Helper, Write-Usage, and Stop-Usage.
check_helper_headers() {
    local helper part
    for helper in "$HELPERS"/*.ps1; do
        for part in '^# Author: ' '^# Usage: ' '^# Exit status: ' '^function Stop-Helper {' \
            '^function Write-Usage {' '^function Stop-Usage {' '^function Invoke-Main {'; do
            grep -q -- "$part" "$helper" || fail "helper headers" "${helper##*/} has no line matching $part"
        done
    done
    pass "every helper has the same header and functions"
}

# check_helpers checks every init helper, and that what each creates parses; the PowerShell files are also linted when
# PSScriptAnalyzer is installed.
check_helpers() {
    local home output status=0 lint=0
    if [[ -z $PWSH ]]; then
        skip "helpers" "pwsh is not installed"
        return
    fi
    check_init_helper "$(new_home)" init-local.ps1 .config/powershell/profile.d/local.ps1
    check_init_helper "$(new_home)" init-scoop-config.ps1 .config/scoop/config.json
    # Scoop reads its configuration from XDG_CONFIG_HOME when that is set, so init-scoop-config.ps1 writes it there
    # instead.
    home=$(new_home)
    CHECK_CONFIG_HOME=$(native_path "$home/xdg") run_helper "$home" init-scoop-config.ps1
    [[ $HELPER_STATUS -eq 0 && -f $home/xdg/scoop/config.json && ! -e $home/.config ]] ||
        fail "init-scoop-config.ps1, XDG_CONFIG_HOME" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    pass "init-scoop-config.ps1 creates the configuration in XDG_CONFIG_HOME when that is set"
    home=$(new_home)
    check_init_helper "$home" init-profile.ps1 "$STUB" -Path "$(native_path "$home/$STUB")"

    # Where PowerShell runs the dotfiles' profile itself, as on Linux and macOS, init-profile.ps1 writes nothing: a stub
    # there would load itself forever.
    home=$(new_home)
    run_helper "$home" init-profile.ps1 -Path "$(native_path "$home/.config/powershell/profile.ps1")"
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == *'no stub is needed'* &&
        ! -e $home/.config/powershell/profile.ps1 ]] ||
        fail "init-profile.ps1, the profile itself" "exit status $HELPER_STATUS: $HELPER_OUTPUT"

    home=$(new_home)
    run_helper "$home" init-local.ps1
    run_helper "$home" init-scoop-config.ps1
    install_stub "$home"
    output=$(bash "$REPO/scripts/check-powershell.sh" \
        "$(native_path "$home/.config/powershell/profile.d/local.ps1")" \
        "$(native_path "$home/$STUB")" 2>&1) || lint=$?
    [[ $lint -eq 0 || $lint -eq 4 ]] || fail "init-local.ps1 and init-profile.ps1, what they write" "$output"
    output=$(JSON_FILES=$(native_path "$home/.config/scoop/config.json") \
        "$PWSH" -NoLogo -NoProfile -NonInteractive -Command "$JSON_CHECK" 2>&1) || status=$?
    [[ $status -eq 0 ]] || fail "init-scoop-config.ps1, configuration" "$output"
    pass "the starter local.ps1, the profile stub, and the Scoop configuration parse"
}

# render_prompt THEME HOME DIR WIDTH prints the prompt that oh-my-posh renders for PowerShell from the theme file THEME
# with HOME for the directory DIR at WIDTH columns, without colors (--plain), and returns its status. env -i keeps out a
# live Oh My Posh session, whose cached config would otherwise be rendered in place of --config; on Windows, oh-my-posh
# still gets the system directory and a temporary directory, and HOME's AppData for its cache.
render_prompt() {
    env -i HOME="$2" USERPROFILE="$(native_path "$2")" PATH="$PATH" \
        LOCALAPPDATA="$(native_path "$2/AppData/Local")" APPDATA="$(native_path "$2/AppData/Roaming")" \
        SYSTEMROOT="${SYSTEMROOT:-}" TEMP="${TEMP:-/tmp}" TMP="${TMP:-/tmp}" \
        LANG=en_US.UTF-8 TERM=xterm-256color \
        oh-my-posh print primary --config "$(native_path "$1")" --shell pwsh --plain \
        --pwd "$(native_path "$3")" --terminal-width "$4" 2>&1
}

# leads_with_clock LINE succeeds when LINE starts with the date and time in the style of GNU date with a 12-hour clock,
# preceded only by glyphs, brackets, and spaces. Matching a regular expression across Nerd Font glyphs depends on the
# locale, which Git Bash leaves unset, so it cuts off what comes before the weekday and month and matches only the ASCII
# text from there.
leads_with_clock() {
    local clock='^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9][0-9] [0-9]{2}:[0-9]{2}:[0-9]{2} (AM|PM) [^ ]+ [0-9]{4}'
    local prefix=${1%%[A-Z][a-z][a-z] [A-Z][a-z][a-z] *}
    [[ $prefix != *[A-Za-z0-9]* && ${1#"$prefix"} =~ $clock ]]
}

# Every theme except jandedobbeleer, which stays identical to upstream, starts its top line with the date and time (see
# leads_with_clock) and shows the directory on that line; a theme with a right-aligned part moves that part to a line of
# its own when the terminal is too narrow for both. Runs when oh-my-posh is installed. A template error would print in
# place of the time (with a stray % or none at all).
check_prompt_themes() {
    local home dir theme name output status top
    if ! command -v oh-my-posh >/dev/null; then
        skip "oh-my-posh themes render" "oh-my-posh is not installed"
        return
    fi
    home=$(new_home)
    dir="$home/prompt-dir"
    mkdir "$dir"
    for theme in "$REPO"/home/.config/oh-my-posh/themes/*.omp.json; do
        name=${theme##*/}
        name=${name%.omp.json}
        [[ $name != jandedobbeleer ]] || continue
        status=0
        output=$(render_prompt "$theme" "$home" "$dir" 120) || status=$?
        top=${output%%$'\n'*}
        if [[ $status -ne 0 || $output == *'%'* || $top != *prompt-dir* ]] || ! leads_with_clock "$top"; then
            fail "$name theme" "the clock does not lead the top line (exit status $status): $output"
        fi
        if grep -q '"alignment": "right"' "$theme"; then
            status=0
            output=$(render_prompt "$theme" "$home" "$dir" 50) || status=$?
            top=${output%%$'\n'*}
            if [[ $status -ne 0 || $top == *prompt-dir* || $output != *prompt-dir* ]] || ! leads_with_clock "$top"; then
                fail "$name theme, narrow terminal" "exit status $status: $output"
            fi
        fi
        pass "$name theme starts its top line with the date and time"
    done
}

# check_private_files requires .gitignore to keep each machine's own files, which can hold names, emails, and keys, out
# of a commit when one is copied under home/.
check_private_files() {
    local repo path
    if ! command -v git >/dev/null; then
        skip "private files" "git is not installed"
        return
    fi
    repo=$(new_home)
    git init -q "$repo"
    cp "$REPO/.gitignore" "$repo/.gitignore"
    for path in home/.config/powershell/profile.d/local.ps1 home/wsl/.bashrc.d/local.sh \
        home/wsl/.bash_logout.local home/wsl/.inputrc.local home/.gitconfig home/wsl/.gitconfig; do
        git -C "$repo" check-ignore -q "$path" || fail "private files" ".gitignore does not ignore $path"
    done
    pass ".gitignore keeps each machine's own files out of commits"
}

# check_json requires every JSON file in the repository, such as the manifest, the themes, and the Windows Terminal
# fragment, to be valid JSON.
check_json() {
    local path output status=0
    local -a files=()
    if [[ -z $PWSH ]]; then
        skip "JSON" "pwsh is not installed"
        return
    fi
    while IFS= read -r -d '' path; do
        files+=("$(native_path "$path")")
    done < <(find "$REPO" -name .git -prune -o -type f -name '*.json' -print0)
    [[ ${#files[@]} -gt 0 ]] || fail "JSON" "no JSON files found"
    output=$(JSON_FILES=$(printf '%s\n' "${files[@]}") \
        "$PWSH" -NoLogo -NoProfile -NonInteractive -Command "$JSON_CHECK" 2>&1) || status=$?
    [[ $status -eq 0 ]] || fail "JSON" "$output"
    pass "JSON files parse"
}

# check_sister_files requires the files kept identical to match: home/wsl's Oh My Posh themes always match home/'s. When
# the sister repositories are cloned beside this one, the themes also match dotfiles-linux's and dotfiles-macos', and
# every file in home/wsl but those in WSL_OWN matches dotfiles-linux's home/. CI has only this repository, so that part
# skips.
check_sister_files() {
    local sister file theme path own checked=0
    for theme in "$REPO"/home/.config/oh-my-posh/themes/*.omp.json; do
        cmp -s "$theme" "$WSL_HOME/.config/oh-my-posh/themes/${theme##*/}" ||
            fail "sister files" "home/wsl's ${theme##*/} differs from home/'s"
    done
    for theme in "$WSL_HOME"/.config/oh-my-posh/themes/*.omp.json; do
        [[ -f $REPO/home/.config/oh-my-posh/themes/${theme##*/} ]] ||
            fail "sister files" "home/wsl has ${theme##*/}, which home/ lacks"
    done
    for sister in dotfiles-linux dotfiles-macos; do
        [[ -d $REPO/../$sister/home ]] || continue
        for theme in "$REPO"/home/.config/oh-my-posh/themes/*.omp.json; do
            file="$REPO/../$sister/home/.config/oh-my-posh/themes/${theme##*/}"
            [[ -f $file ]] || fail "sister files" "$sister has no ${theme##*/}"
            cmp -s "$theme" "$file" || fail "sister files" "${theme##*/} differs from $sister's"
        done
        for file in extensions.txt extensions-ai.txt extensions-additional.txt extensions-devtools.txt extensions-replaced.txt; do
            cmp -s "$REPO/home/.config/vscode/$file" "$REPO/../$sister/home/.config/vscode/$file" ||
                fail "sister files" "the VS Code $file differ from $sister's"
        done
        checked=$((checked + 1))
    done
    if [[ -d $REPO/../dotfiles-linux/home ]]; then
        while IFS= read -r -d '' file; do
            path=${file#"$WSL_HOME/"}
            for own in "${WSL_OWN[@]}"; do
                [[ $path != "$own" ]] || continue 2
            done
            [[ -f $REPO/../dotfiles-linux/home/$path ]] || fail "sister files" "dotfiles-linux has no home/$path"
            cmp -s "$file" "$REPO/../dotfiles-linux/home/$path" ||
                fail "sister files" "home/wsl/$path differs from dotfiles-linux's home/$path"
        done < <(find "$WSL_HOME" -type f -print0)
    fi
    if [[ $checked -eq 0 ]]; then
        skip "sister files" "home/wsl's themes match home/'s; dotfiles-linux and dotfiles-macos are not cloned beside this repository"
        return
    fi
    pass "home/wsl matches dotfiles-linux but for its own files, and the themes and VS Code extensions match everywhere"
}

# check_wsl_home checks the files homeskillet links into the WSL home: every bash file parses and every file has LF line
# endings, which bash in WSL needs; and the login shell's files, .bash_profile then .bashrc and its snippets, load
# silently from a copy of home/wsl with only the base system's commands.
check_wsl_home() {
    local file home output expected status=0
    while IFS= read -r -d '' file; do
        if grep -q $'\r' "$file"; then fail "home/wsl" "${file#"$REPO/"} has CRLF line endings"; fi
        case $file in
            *.sh | */.bashrc | */.bash_profile | */.bash_logout)
                bash -n "$file" || fail "home/wsl" "${file#"$REPO/"} does not parse"
                ;;
        esac
    done < <(find "$WSL_HOME" -type f -print0)
    home=$(new_home)
    cp -R "$WSL_HOME/." "$home/"
    output=$(env -i HOME="$home" PATH=/usr/bin:/bin bash "$home/.bash_profile" 2>&1) || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "home/wsl login shell" "exit status $status: $output"
    pass "home/wsl's bash files parse with LF endings, and its login shell loads silently"

    # Snippets between 00-windows-path.sh and zz-windows-path.sh see no Windows folder; afterward those come last, once,
    # in order, even in a nested shell. GOBIN is a folder already on PATH, so an installed Go adds none.
    cat >"$home/.bashrc.d/local.sh" <<'BASH'
seen=$PATH
BASH
    mkdir -p "$home/.config/go"
    printf 'GOBIN=%s\n' "$home/.local/bin" >"$home/.config/go/env"
    output=$(env -i HOME="$home" PATH="/usr/bin:/mnt/c/One Two:/bin:/mnt/d:/mnt/data/bin" bash -s 2>&1 <<'BASH'
. "$HOME/.bashrc"
. "$HOME/.bashrc"
printf '%s|%s' "$seen" "$PATH"
BASH
    ) || status=$?
    expected="$home/.local/bin:$home/bin:/usr/bin:/bin:/mnt/data/bin:$home/.local/share/helpers/sh"
    [[ $status -eq 0 && $output == "$expected|$expected:/mnt/c/One Two:/mnt/d" ]] ||
        fail "home/wsl, Windows' PATH" "exit status $status: $output"
    pass "WSL's snippets load without Windows' PATH, which comes back last"
}

# check_manifests checks bootstrap.json and dotfiles.json against the rules AGENTS.md gives them (see MANIFEST_CHECK),
# without a manager, then checks that a copy whose bootstrap.json breaks each rule about done checks and inputs once is
# caught, with exactly those problems.
check_manifests() {
    local output status=0 repo expected
    if [[ -z $PWSH ]]; then
        skip "manifests" "pwsh is not installed"
        return
    fi
    output=$(CHECK_REPO=$(native_path "$REPO") \
        "$PWSH" -NoLogo -NoProfile -NonInteractive -Command "$MANIFEST_CHECK" 2>&1) || status=$?
    [[ $status -eq 0 && -z $output ]] || fail "manifests" "exit status $status: $output"
    pass "bootstrap.json installs tools and dotfiles.json creates files, each for Windows, sharing no step"

    repo=$(mktemp -d "$TEST_ROOT/manifests.XXXXXX")
    cp -R "$REPO/home" "$REPO/dotfiles.json" "$repo/"
    cat >"$repo/bootstrap.json" <<'JSON'
{
  "platforms": ["windows"],
  "setup": [
    { "name": "always", "run": ["pwsh", "-File", "home/.local/share/helpers/pwsh/install-packages.ps1"] },
    { "name": "outside", "run": ["pwsh"], "inputs": ["scripts/check-secrets.sh"] },
    { "name": "missing", "run": ["pwsh"], "inputs": ["home/.config/winget/missing.psd1"] },
    { "name": "wsl-crossed", "run": ["bash"], "platforms": ["linux"], "inputs": ["home/.config/winget/packages.psd1"] }
  ]
}
JSON
    expected="the always step has no creates, provides, or inputs, so setup offers it every run
the outside step's input scripts/check-secrets.sh is not under home/
the missing step uses home/.config/winget/missing.psd1, which does not exist
the wsl-crossed step is for WSL but uses home/.config/winget/packages.psd1"
    status=0
    output=$(CHECK_REPO=$(native_path "$repo") \
        "$PWSH" -NoLogo -NoProfile -NonInteractive -Command "$MANIFEST_CHECK" 2>&1) || status=$?
    output=${output//$'\r'/}
    [[ $status -eq 1 && $output == "$expected" ]] ||
        fail "manifests, broken copy" "exit status $status: $output"
    pass "every step says how setup knows it is done, and its inputs are files under its own part of home/"
}

# step_names MANIFEST PLATFORM prints the name of each setup step MANIFEST lists for PLATFORM, windows or linux, one per
# line: a step that names "linux" in its own platforms is for Linux, and every other one takes the manifests' Windows
# default. Each step's entry ends at its closing brace.
step_names() {
    awk -v platform="$2" '
        BEGIN { RS = "}" }
        match($0, /"name": *"[^"]*"/) {
            name = substr($0, RSTART, RLENGTH)
            sub(/^"name": *"/, "", name)
            sub(/"$/, "", name)
            linux = ($0 ~ /"platforms": *\["linux"\]/)
            if ((platform == "linux") == linux) print name
        }' "$1"
}

# check_vscode_extensions checks, against a stand-in code that keeps what is installed in $HOME/installed and logs each
# install, that install-vscode.ps1 installs only what its list lacks, in one run, and names what did not install
# (BROKEN); a bad line, a stray word, or no VS Code changes nothing. The list this repository ships parses.
check_vscode_extensions() {
    local home bin empty list expected
    if [[ -z $PWSH ]]; then
        skip "install-vscode.ps1" "pwsh is not installed"
        return
    fi
    home=$(new_home)
    bin=$(new_home)
    empty=$(new_home)
    cat >"$bin/code.ps1" <<'POWERSHELL'
$installed = Join-Path $env:HOME 'installed'
if ($args[0] -eq '--list-extensions') { Get-Content -LiteralPath $installed; exit 0 }
Add-Content -LiteralPath (Join-Path $env:HOME 'log') "$args"
foreach ($id in $args | Where-Object { $_ -notlike '--*install-extension' }) {
    if ($id -eq $env:BROKEN) { "Extension '$id' not found." }
    elseif ($args[0] -eq '--uninstall-extension') {
        Set-Content -LiteralPath $installed @(Get-Content -LiteralPath $installed | Where-Object { $_ -ne $id })
    }
    elseif ($id -eq $env:BUILT_IN) { "Extension '$id' v1.0.0 is already installed. Use '--force' option to update." }
    else { Add-Content -LiteralPath $installed $id }
}
exit [int][bool]$env:BROKEN
POWERSHELL
    list=$home/list
    printf 'Example.One\n' >"$home/installed"
    printf '# a comment\n\nexample.one\nexample.two  # after an ID\nexample.three\n' >"$list"
    list=$(native_path "$list")
    PATH=$bin run_helper "$home" install-vscode.ps1 -Path "$list" -DryRun
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == *'Would install: example.two example.three' && ! -e $home/log ]] ||
        fail "install-vscode.ps1 -DryRun" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    PATH=$bin BROKEN=example.two run_helper "$home" install-vscode.ps1 -Path "$list"
    [[ $HELPER_STATUS -eq 1 && $HELPER_OUTPUT == *"Extension 'example.two' not found."*'not installed: example.two; '* &&
        $(tr -d '\r' <"$home/log") == '--install-extension example.two --install-extension example.three' ]] ||
        fail "install-vscode.ps1, one fails" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    PATH=$bin run_helper "$home" install-vscode.ps1 -Path "$list"
    [[ $HELPER_STATUS -eq 0 && $(tr -d '\r' <"$home/log" | tail -n 1) == '--install-extension example.two' ]] ||
        fail "install-vscode.ps1" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    PATH=$bin run_helper "$home" install-vscode.ps1 -Path "$list"
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == *'Every listed extension is installed.' ]] ||
        fail "install-vscode.ps1, all installed" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    printf 'example.four\n' >"$home/built-in"
    PATH=$bin BUILT_IN=example.four run_helper "$home" install-vscode.ps1 -Path "$(native_path "$home/built-in")"
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == *'Installed every missing extension.' ]] ||
        fail "install-vscode.ps1, built in" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    printf 'Keep.Me\nExample.Old\n' >"$home/installed"
    printf 'example.old  # what replaces it\nexample.gone\n' >"$home/old"
    for expected in '*not removed: Example.Old; *' '*Removed every replaced extension.' 'No replaced extension is installed.'; do
        PATH=$bin BROKEN=$([[ $expected != *'not removed'* ]] || echo example.old) \
            run_helper "$home" install-vscode.ps1 -Remove -Path "$(native_path "$home/old")"
        # shellcheck disable=SC2053 # a pattern on purpose
        [[ $HELPER_OUTPUT == $expected ]] || fail "install-vscode.ps1 -Remove" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    done
    [[ $(tr -d '\r' <"$home/installed") == Keep.Me ]] || fail "install-vscode.ps1 -Remove" "left: $(<"$home/installed")"
    PATH=$bin run_helper "$home" install-vscode.ps1 -Remove \
        -Path "$(native_path "$REPO/home/.config/vscode/extensions-replaced.txt")"
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'No replaced extension is installed.' ]] ||
        fail "install-vscode.ps1, shipped extensions-replaced.txt" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    PATH=$bin run_helper "$home" install-vscode.ps1 stray
    [[ $HELPER_STATUS -eq 2 ]] || fail "install-vscode.ps1, usage" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    PATH=$empty LOCALAPPDATA='' PROGRAMFILES='' run_helper "$home" install-vscode.ps1 -Path "$list" -DryRun
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'Would install VS Code, then the extensions' ]] ||
        fail "install-vscode.ps1, no VS Code" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    for list in extensions.txt extensions-ai.txt extensions-additional.txt extensions-devtools.txt; do
        PATH=$bin run_helper "$home" install-vscode.ps1 -DryRun -Path "$(native_path "$REPO/home/.config/vscode/$list")"
        [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == *'Would install: '* ]] ||
            fail "install-vscode.ps1, shipped $list" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    done
    list=$(grep -hv '^#' "$REPO"/home/.config/vscode/extensions* | sort -f | uniq -di)
    [[ -z $list ]] || fail "VS Code extensions" "listed twice: $list"
    printf 'not-an-id\n' >"$home/bad"
    PATH=$bin run_helper "$home" install-vscode.ps1 -Path "$(native_path "$home/bad")"
    [[ $HELPER_STATUS -eq 1 && $HELPER_OUTPUT == *'not an extension ID'* ]] ||
        fail "install-vscode.ps1, bad ID" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    pass "install-vscode.ps1 installs only missing extensions, in one run, and reports failures"
}

# check_vscode_settings checks that init-vscode.ps1 creates settings.json and keybindings.json, or adds what each lacks
# at its start, keeping what is there, your values included, and a backup; a second run and -DryRun change nothing. It
# covers every VS Code in use and their profiles, and a file it cannot read is left alone without stopping the rest.
check_vscode_settings() {
    local home dir old
    local copy=workbench.action.terminal.copyAndClearSelection paste=workbench.action.terminal.paste
    if [[ -z $PWSH ]]; then
        skip "init-vscode.ps1" "pwsh is not installed"
        return
    fi
    home=$(new_home)
    dir="$home/AppData/Roaming/Code/User"
    run_helper "$home" init-vscode.ps1 -DryRun
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'Would add to '* && ! -e $dir ]] ||
        fail "init-vscode.ps1 -DryRun" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    run_helper "$home" init-vscode.ps1
    [[ $HELPER_STATUS -eq 0 && $(<"$dir/settings.json") == '{
    "telemetry.telemetryLevel": "off",
    "extensions.ignoreRecommendations": true,
    "extensions.showRecommendationsOnlyOnDemand": true,
    "workbench.remoteIndicator.showExtensionRecommendations": false,
    "python.terminal.shellIntegration.enabled": false,
    "editor.rulers": [120],
    "prettier.printWidth": 120
}' && $(<"$dir/keybindings.json") == '[
    { "key": "ctrl+c", "command": "'"$copy"'",
      "when": "terminalFocus && terminalTextSelected || terminalTextSelectedInFocused" },
    { "key": "ctrl+v", "command": "'"$paste"'", "when": "terminalFocus" }
]' ]] || fail "init-vscode.ps1, new files" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    run_helper "$home" init-vscode.ps1
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'Already set: '*'Already set: '* ]] ||
        fail "init-vscode.ps1, again" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    old='// Mine
{
    "editor.fontSize": 14,
    "extensions.ignoreRecommendations": false
}'
    printf '%s\n' "$old" >"$dir/settings.json"
    printf '[]\n' >"$dir/keybindings.json"
    run_helper "$home" init-vscode.ps1
    [[ $HELPER_STATUS -eq 0 && $(<"$dir/settings.json") == '// Mine
{
    "telemetry.telemetryLevel": "off",
    "extensions.showRecommendationsOnlyOnDemand": true,
    "workbench.remoteIndicator.showExtensionRecommendations": false,
    "python.terminal.shellIntegration.enabled": false,
    "editor.rulers": [120],
    "prettier.printWidth": 120,
    "editor.fontSize": 14,
    "extensions.ignoreRecommendations": false
}' && $(cat "$dir"/settings.json.bak.*) == "$old" && $(<"$dir/keybindings.json") == *"\"$paste\""* ]] ||
        fail "init-vscode.ps1, existing files" "exit status $HELPER_STATUS: $HELPER_OUTPUT: $(<"$dir/settings.json")"

    home=$(new_home)
    dir="$home/AppData/Roaming/Code - Insiders/User"
    mkdir -p "$dir/profiles/1a2b" "$dir/profiles/builtin" "$home/AppData/Roaming/VSCodium/User"
    printf '{}\n' >"$dir/profiles/1a2b/settings.json"
    printf '{ "inline": 1 }\n' >"$dir/settings.json"
    run_helper "$home" init-vscode.ps1
    [[ $HELPER_STATUS -eq 1 && $HELPER_OUTPUT == *'has no line holding only {; add these yourself'* &&
        $(<"$dir/settings.json") == '{ "inline": 1 }' && ! -e $dir/profiles/builtin/settings.json ]] ||
        fail "init-vscode.ps1, every VS Code" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    for dir in "$dir/profiles/1a2b" "$home/AppData/Roaming/VSCodium/User"; do
        [[ $(<"$dir/settings.json") == *ignoreRecommendations* && $(<"$dir/keybindings.json") == *"\"$copy\""* ]] ||
            fail "init-vscode.ps1, every VS Code" "$dir is not set: $HELPER_OUTPUT"
    done
    run_helper "$home" init-vscode.ps1 stray
    [[ $HELPER_STATUS -eq 2 ]] || fail "init-vscode.ps1, usage" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    pass "init-vscode.ps1 hides recommendations and sets the terminal keys once, keeping your settings and a backup"
}

# check_font_installer checks install-font.ps1 in a folder of its own, without registering or downloading: what it would
# do, a file it installs once, the winget command for a package, and the arguments it refuses.
check_font_installer() {
    local home fonts call expected
    if [[ -z $PWSH ]]; then
        skip "install-font.ps1" "pwsh is not installed"
        return
    fi
    home=$(new_home)
    fonts="$home/fonts"
    printf mine >"$home/Mine.ttf"
    INSTALL_FONT_DIR=$(native_path "$fonts") run_helper "$home" install-font.ps1 -DryRun
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'Would install the Meslo Nerd Font into '* && ! -e $fonts ]] ||
        fail "install-font.ps1 -DryRun" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    for expected in 'Installed 1 font files into ' 'Mine.ttf is already installed in '; do
        INSTALL_FONT_DIR=$(native_path "$fonts") run_helper "$home" install-font.ps1 -Path "$(native_path "$home/Mine.ttf")"
        [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == "$expected"* && $(<"$fonts/Mine.ttf") == mine ]] ||
            fail "install-font.ps1 -Path" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    done
    mkdir "$home/bin"
    cat >"$home/bin/winget.ps1" <<'POWERSHELL'
"winget $args"
exit [int]$env:FAIL
POWERSHELL
    PATH="$home/bin:$PATH" run_helper "$home" install-font.ps1 -Id Example.Font
    [[ $HELPER_STATUS -eq 0 && $HELPER_OUTPUT == 'winget install --id Example.Font --exact --source winget-font '* ]] ||
        fail "install-font.ps1 -Id" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    PATH="$home/bin:$PATH" FAIL=1 run_helper "$home" install-font.ps1 -Id Example.Font
    [[ $HELPER_STATUS -eq 1 && $HELPER_OUTPUT == *'could not install Example.Font'* ]] ||
        fail "install-font.ps1 -Id, failure" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    for call in '-Path none.ttf|1|does not exist' '-Path notes.txt|2|not a .ttf' '-Id A -Path b.ttf|2|not both' 'stray|2|unexpected argument'; do
        # shellcheck disable=SC2086 # the arguments are split on purpose
        run_helper "$home" install-font.ps1 ${call%%|*}
        [[ $call == *"|$HELPER_STATUS|"* && $HELPER_OUTPUT == *"${call##*|}"* ]] ||
            fail "install-font.ps1 ${call%%|*}" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    done
    pass "install-font.ps1 installs font files once, and font packages with winget"
}

# check_install_packages checks that install-packages.ps1 -DryRun prints an exact winget install for every package
# packages.psd1 lists, without needing winget, and that a missing list and a bad argument fail. Against a stand-in
# winget (see WINGET_STANDIN), alone on PATH, it requires one line per package saying what happened, winget's output
# only for the package that failed, and failure for that package alone; with -NoUpgrade, installed packages share one
# line and winget never runs for them, so the failing one is not tried.
check_install_packages() {
    local home bin list id ids line
    if [[ -z $PWSH ]]; then
        skip "install-packages.ps1" "pwsh is not installed"
        return
    fi
    home=$(new_home)
    ids=$(CHECK_PACKAGES=$PACKAGES "$PWSH" -NoLogo -NoProfile -NonInteractive \
        -Command "$PACKAGE_IDS") ||
        fail "packages.psd1" "$ids"
    [[ -n $ids ]] || fail "packages.psd1" "it lists no packages"
    run_helper "$home" install-packages.ps1 -DryRun -Path "$PACKAGES"
    [[ $HELPER_STATUS -eq 0 ]] || fail "install-packages.ps1 -DryRun" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    while IFS= read -r id; do
        id=${id%$'\r'}
        [[ $HELPER_OUTPUT == *"winget install --id $id --exact --source winget "* ]] ||
            fail "install-packages.ps1 -DryRun" "no winget install for $id: $HELPER_OUTPUT"
    done <<<"$ids"
    run_helper "$home" install-packages.ps1 -DryRun
    [[ $HELPER_STATUS -eq 1 && $HELPER_OUTPUT == *missing* ]] ||
        fail "install-packages.ps1, missing list" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    run_helper "$home" install-packages.ps1 -Bogus
    [[ $HELPER_STATUS -eq 2 ]] || fail "install-packages.ps1, usage" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    run_helper "$home" install-packages.ps1 stray -DryRun
    [[ $HELPER_STATUS -eq 2 ]] || fail "install-packages.ps1, stray word" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    pass "install-packages.ps1 -DryRun installs every package packages.psd1 lists"

    bin=$(new_home)
    printf '%s' "$WINGET_STANDIN" >"$bin/winget.ps1"
    list=$home/packages.psd1
    {
        printf '@{ WingetPackages = @(\n'
        while IFS='=' read -r id _; do
            printf "    @{ Id = '%s'; Name = '%s' }\n" "$id" "$id"
        done <<<"$WINGET_STATUS"
        printf ') }\n'
    } >"$list"
    PATH=$bin CHECK_WINGET_STATUS=$WINGET_STATUS CHECK_WINGET_INSTALLED=$WINGET_INSTALLED \
        run_helper "$home" install-packages.ps1 -Path "$(native_path "$list")"
    [[ $HELPER_STATUS -eq 1 ]] || fail "install-packages.ps1, a failed installer" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    for line in 'Example.New ... installed' 'Example.Upgraded ... upgraded' 'Example.Current ... up to date' \
        'Example.Kept ... already installed' 'Example.SelfUpdating ... installed; winget cannot upgrade it' \
        'Example.Broken ... failed, exit 0x8A150006' '    winget output for Example.Broken' \
        'Open a new terminal' 'failed: Example.Broken (exit 0x8A150006); '; do
        [[ $HELPER_OUTPUT == *"$line"* ]] || fail "install-packages.ps1, its report" "no '$line' in: $HELPER_OUTPUT"
    done
    [[ $HELPER_OUTPUT != *"winget output for Example.New"* ]] ||
        fail "install-packages.ps1, its report" "it shows winget's output for a package that installed: $HELPER_OUTPUT"
    PATH=$bin CHECK_WINGET_STATUS=$WINGET_STATUS CHECK_WINGET_INSTALLED=$WINGET_INSTALLED \
        run_helper "$home" install-packages.ps1 -Path "$(native_path "$list")" -NoUpgrade
    [[ $HELPER_STATUS -eq 0 &&
        $HELPER_OUTPUT == *"Already installed: Example.Upgraded, Example.Current, Example.SelfUpdating, Example.Broken"* &&
        $HELPER_OUTPUT == *'Example.New ... installed'* ]] ||
        fail "install-packages.ps1 -NoUpgrade" "exit status $HELPER_STATUS: $HELPER_OUTPUT"
    pass "install-packages.ps1 reports each package in one line, and -NoUpgrade runs winget only for missing ones"
}

# check_manager_platform checks that nothing applies on macOS, which homeskillet reports as an error naming the
# platforms that do: Windows, through the manifests, and Linux, through home/wsl and the WSL steps.
check_manager_platform() {
    local home output status=0
    home=$(new_home)
    output=$("$MANAGER" status --repo "$REPO" --home "$home" --platform darwin 2>&1) || status=$?
    [[ $status -ne 0 && $output == *windows* ]] ||
        fail "platforms" "expected nothing to apply on macOS, got status $status: $output"
    pass "nothing applies on macOS"
}

# check_manager_check runs the manager's own validation of both manifests and every file, for every platform:
# `homeskillet check` prints valid<TAB>REPO and exits 0, or one issue<TAB>TEXT line per problem and exits 1. A
# homeskillet without the command is older than MANAGER_MINIMUM, which the failure names.
check_manager_check() {
    local output status=0
    output=$("$MANAGER" check "$REPO" 2>&1) || status=$?
    if [[ $status -ne 0 && $output == *'unknown command "check"'* ]]; then
        fail "homeskillet check" "this homeskillet has no check command; the checks need $MANAGER_MINIMUM or later"
    fi
    [[ $status -eq 0 && $output == valid$'\t'* ]] || fail "homeskillet check" "exit status $status: $output"
    pass "homeskillet check finds both manifests and every file valid for every platform"
}

# check_manager_integration links, relinks, checks, and unlinks every file under home/ but home/wsl in an empty home,
# acting for Windows, then dry-runs the setup steps, which must be the Windows ones alone.
check_manager_integration() {
    local home setup_home path state name first before_bootstrap before_dotfiles count=0 listed=0
    local -a paths=()
    home=$(new_home)
    # The expected links are every file under home/ but home/wsl, found the way homeskillet discovers them (skipping
    # .DS_Store, Thumbs.db, desktop.ini, and .git, in any case), so nothing here lists them.
    while IFS= read -r -d '' path; do
        paths+=("${path#"$REPO/home/"}")
    done < <(find "$REPO/home" \( -iname .git -o -path "$WSL_HOME" \) -prune -o \( -type f -o -type l \) \
        ! -iname .DS_Store ! -iname Thumbs.db ! -iname desktop.ini -print0)
    [[ ${#paths[@]} -gt 0 ]] || fail "link" "no files found under $REPO/home"

    manage "$home" link --dry-run
    [[ -z $(ls -A "$home") ]] || fail "link --dry-run" "it changed the test home"
    pass "link --dry-run changes nothing"

    manage "$home" link
    manage "$home" link
    for path in "${paths[@]}"; do
        [[ -L $home/$path && $(readlink "$home/$path") == "$REPO/home/$path" ]] ||
            fail "link" "$path does not link to $REPO/home/$path"
    done
    [[ ! -e $home/wsl ]] ||
        fail "link" "it linked home/wsl into the Windows home; the checks need homeskillet $MANAGER_MINIMUM or later"
    pass "link links every file under home/ but home/wsl, and is idempotent"

    manage "$home" status
    while IFS=$'\t' read -r state _; do
        [[ $state == linked ]] || fail "status" "unexpected state '$state'"
    done <<<"$MANAGER_OUTPUT"
    pass "status reports every file linked"

    manage "$home" unlink
    for path in "${paths[@]}"; do
        [[ ! -e $home/$path && ! -L $home/$path ]] || fail "unlink" "$path remains"
    done
    pass "unlink removes every link"

    # unlink leaves parent directories behind, so the dry run gets a fresh home.
    setup_home=$(new_home)
    manage "$setup_home" setup --dry-run
    [[ -n $MANAGER_OUTPUT ]] || fail "setup --dry-run" "no steps listed"
    [[ -z $(ls -A "$setup_home") ]] || fail "setup --dry-run" "it changed the test home"
    pass "setup --dry-run lists the steps and changes nothing"

    # The manager offers every step of bootstrap.json, then dotfiles.json's; one older than MANAGER_MINIMUM reads only
    # dotfiles.json and offers none of bootstrap.json's. The WSL steps are for Linux, so none is offered here.
    while IFS= read -r name; do
        [[ $MANAGER_OUTPUT == *$'\t'"$name"$'\t'* ]] ||
            fail "setup --dry-run" "dotfiles.json's $name step is not listed: $MANAGER_OUTPUT"
    done < <(step_names "$REPO/dotfiles.json" windows)
    while IFS= read -r name; do
        [[ $MANAGER_OUTPUT != *$'\t'"$name"$'\t'* ]] ||
            fail "setup --dry-run" "the Linux step $name is offered for Windows: $MANAGER_OUTPUT"
    done < <(step_names "$REPO/bootstrap.json" linux; step_names "$REPO/dotfiles.json" linux)
    while IFS= read -r name; do
        count=$((count + 1))
        if [[ $MANAGER_OUTPUT == *$'\t'"$name"$'\t'* ]]; then
            listed=$((listed + 1))
        fi
    done < <(step_names "$REPO/bootstrap.json" windows)
    if [[ $listed -eq 0 ]]; then
        fail "setup --dry-run" "this homeskillet reads only dotfiles.json; the checks need $MANAGER_MINIMUM or later"
    elif [[ $listed -eq $count ]]; then
        first=$(step_names "$REPO/bootstrap.json" windows | head -n 1)
        before_bootstrap=${MANAGER_OUTPUT%%$'\t'"$first"$'\t'*}
        first=$(step_names "$REPO/dotfiles.json" windows | head -n 1)
        before_dotfiles=${MANAGER_OUTPUT%%$'\t'"$first"$'\t'*}
        [[ ${#before_bootstrap} -lt ${#before_dotfiles} ]] ||
            fail "setup --dry-run" "bootstrap.json's steps do not come first: $MANAGER_OUTPUT"
        pass "setup --dry-run offers bootstrap.json's steps, then dotfiles.json's"
    else
        fail "setup --dry-run" "only $listed of bootstrap.json's $count steps are listed: $MANAGER_OUTPUT"
    fi

    # The profile step is done once the stub exists in Documents: the manager resolves {documents} in "creates" to the
    # test home's Documents.
    [[ $MANAGER_OUTPUT == *$'pending\tprofile\t'* ]] ||
        fail "setup --dry-run, profile" "the profile step is not pending in an empty home: $MANAGER_OUTPUT"
    mkdir -p "$setup_home/${STUB%/*}"
    : >"$setup_home/$STUB"
    manage "$setup_home" setup --dry-run
    [[ $MANAGER_OUTPUT == *$'done\tprofile\t'* ]] ||
        fail "setup --dry-run, profile" \
            "the step is not done with the stub in Documents; the checks need homeskillet $MANAGER_MINIMUM or later: $MANAGER_OUTPUT"
    pass "the profile step is done once the stub is in Documents"
}

# check_manager_wsl links into an empty home acting for Linux, as `homeskillet wsl link` does inside the distribution:
# every file under home/wsl lands at the same path in the home, and nothing from the rest of home/. Then it dry-runs
# setup, which must offer the Linux steps alone, bootstrap.json's first.
check_manager_wsl() {
    local home setup_home path name first before_bootstrap before_dotfiles
    local -a paths=()
    while IFS= read -r -d '' path; do
        paths+=("${path#"$WSL_HOME/"}")
    done < <(find "$WSL_HOME" -type f -print0)
    home=$(new_home)
    MANAGER_PLATFORM=linux manage "$home" link
    [[ -L $home/.bashrc ]] ||
        fail "link, Linux" "it did not link home/wsl; the checks need homeskillet $MANAGER_MINIMUM or later"
    for path in "${paths[@]}"; do
        [[ -L $home/$path && $(readlink "$home/$path") == "$WSL_HOME/$path" ]] ||
            fail "link, Linux" "$path does not link to $WSL_HOME/$path"
    done
    [[ ! -e $home/wsl && ! -e $home/.config/powershell && ! -e $home/AppData ]] ||
        fail "link, Linux" "it linked files meant for Windows: $(ls -A "$home")"
    pass "acting for Linux, link links every file under home/wsl into the home, and nothing else"

    setup_home=$(new_home)
    MANAGER_PLATFORM=linux manage "$setup_home" setup --dry-run
    [[ -z $(ls -A "$setup_home") ]] || fail "setup --dry-run, Linux" "it changed the test home"
    while IFS= read -r name; do
        [[ $MANAGER_OUTPUT == *$'\t'"$name"$'\t'* ]] ||
            fail "setup --dry-run, Linux" "the Linux step $name is not listed: $MANAGER_OUTPUT"
    done < <(step_names "$REPO/bootstrap.json" linux; step_names "$REPO/dotfiles.json" linux)
    while IFS= read -r name; do
        [[ $MANAGER_OUTPUT != *$'\t'"$name"$'\t'* ]] ||
            fail "setup --dry-run, Linux" "the Windows step $name is offered for Linux: $MANAGER_OUTPUT"
    done < <(step_names "$REPO/bootstrap.json" windows; step_names "$REPO/dotfiles.json" windows)
    first=$(step_names "$REPO/bootstrap.json" linux | head -n 1)
    before_bootstrap=${MANAGER_OUTPUT%%$'\t'"$first"$'\t'*}
    first=$(step_names "$REPO/dotfiles.json" linux | head -n 1)
    before_dotfiles=${MANAGER_OUTPUT%%$'\t'"$first"$'\t'*}
    [[ ${#before_bootstrap} -lt ${#before_dotfiles} ]] ||
        fail "setup --dry-run, Linux" "bootstrap.json's Linux steps do not come first: $MANAGER_OUTPUT"
    pass "acting for Linux, setup --dry-run offers the WSL steps alone, bootstrap.json's first"
}

# main parses the arguments and runs the checks, then the manager checks when a manager is given.
main() {
    case $# in
        0) ;;
        1)
            if [[ $1 == -h || $1 == --help ]]; then
                usage
                return
            fi
            MANAGER=$(command -v -- "$1") || die "manager not found or not executable: $1"
            [[ -f $MANAGER && -x $MANAGER ]] || die "manager is not an executable file: $1"
            ;;
        *)
            usage >&2
            exit 2
            ;;
    esac
    setup

    check_powershell
    check_profile
    check_psreadline
    check_completion
    check_commands
    check_toolchains
    check_reload
    check_cd_shortcuts
    check_helper_headers
    check_download_retries
    check_helpers
    check_install_packages
    check_vscode_extensions
    check_vscode_settings
    check_font_installer
    check_installers
    check_wsl_state
    check_wsl_home
    check_wsl_helpers
    check_dotnet_hash
    check_go_versions
    check_prompt_themes
    check_private_files
    check_json
    check_manifests
    check_sister_files
    printf 'PowerShell and JSON checks passed.\n'

    if [[ -n $MANAGER ]]; then
        check_manager_platform
        check_manager_check
        check_manager_integration
        check_manager_wsl
        printf 'Manager integration checks passed.\n'
    fi
}
# Execute the main function with all command-line arguments.
main "$@"
