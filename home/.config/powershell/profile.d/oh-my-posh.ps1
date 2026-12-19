# Oh My Posh
# https://ohmyposh.dev/docs/installation/prompt
# Themes: https://ohmyposh.dev/docs/themes
# Font: set the terminal to a Nerd Font (the meslo-nerd-font setup step installs one, and the Windows Terminal fragment
# selects it).
# OHMYPOSH_THEME picks the theme, as on Linux and macOS: the name of a theme in ~\.config\oh-my-posh\themes (without
# .omp.json; bubblesextra by default) or a path to any theme file. Set it in local.ps1, which loads earlier, or in your
# user environment variables. Without Oh My Posh, or with a theme that does not exist, such as none, PowerShell's own
# prompt stays, for another prompt to replace. The prompt loads only in interactive sessions, where the console has
# loaded PSReadLine, so `pwsh -Command` skips its cost. The generated prompt runs only if `oh-my-posh init` produced it
# successfully. When reload runs this again, the module the last run imported is removed first: its own cleanup puts the
# earlier prompt back, so the new one replaces it instead of piling a second module on top. VS Code's shell integration
# wraps the prompt once, after the profile, to mark where each command starts and ends, and never again. So the new
# prompt goes inside that wrapper, or VS Code would lose track of commands until a new terminal.
# https://code.visualstudio.com/docs/terminal/shell-integration
# POSH_STREAMING, 100 unless set, is how many milliseconds the prompt waits for slow parts, such as Git, before it
# appears and they fill in. One background process then serves the session's prompts, instead of a new one for each,
# which is most of a prompt's cost on Windows. Set 0 to turn it off. Oh My Posh keeps the prompt it generated, so run
# `oh-my-posh cache clear` after changing this.
# https://ohmyposh.dev/docs/configuration/streaming
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingInvokeExpression', '',
    Justification = 'Oh My Posh documents running its generated prompt with Invoke-Expression')]
param()

if ((Get-Module PSReadLine) -and (Get-Command oh-my-posh -ErrorAction Ignore)) {
    $ohMyPoshTheme = if ($env:OHMYPOSH_THEME) { $env:OHMYPOSH_THEME } else { 'bubblesextra' }
    if ($ohMyPoshTheme -notmatch '[\\/]') {
        $ohMyPoshTheme = Join-Path $HOME ".config/oh-my-posh/themes/$ohMyPoshTheme.omp.json"
    }
    $ohMyPoshInit = $null
    $ohMyPoshOff = -not (Test-Path -LiteralPath $ohMyPoshTheme -PathType Leaf)
    if (-not $ohMyPoshOff) {
        if (-not $env:POSH_STREAMING) { $env:POSH_STREAMING = '100' }
        # An oh-my-posh that cannot start throws; the prompt stays as it is, silently.
        $ohMyPoshInit = try { oh-my-posh init pwsh --config $ohMyPoshTheme } catch { $null }
        if ($LASTEXITCODE -ne 0) { $ohMyPoshInit = $null }
    }
    # With a theme turned off in an open session, the last run's module goes, and nothing takes its place.
    if ($ohMyPoshInit -or ($ohMyPoshOff -and (Get-Module oh-my-posh-core))) {
        # VS Code keeps the prompt it wraps in $__VSCodeState, which exists only once it has wrapped one.
        if ($__VSCodeState -and (Get-Command prompt).ModuleName -ne 'oh-my-posh-core') {
            $ohMyPoshWrapper = $function:prompt
        }
        if (Get-Module oh-my-posh-core) { Remove-Module oh-my-posh-core }
        if ($ohMyPoshInit) { $ohMyPoshInit | Out-String | Invoke-Expression }
        if ($ohMyPoshWrapper) {
            # Without a new prompt, the wrapper is still there when the module has gone. It must never wrap itself, which
            # would end the session, so PowerShell's own prompt goes inside.
            $__VSCodeState.OriginalPrompt = if ((Get-Command prompt).ModuleName -eq 'oh-my-posh-core') {
                $function:prompt
            } else {
                [scriptblock]::Create([runspace]::DefaultRunspace.InitialSessionState.Commands['prompt'].Definition)
            }
            $function:global:prompt = $ohMyPoshWrapper
        }
    }
    Remove-Variable ohMyPoshTheme, ohMyPoshInit, ohMyPoshOff, ohMyPoshWrapper -ErrorAction Ignore
}

# Update-OhMyPosh (update-omp) upgrades Oh My Posh with winget, in every session. Open a new terminal afterward to load
# the new version's prompt.
# https://ohmyposh.dev/docs/installation/windows
function Update-OhMyPosh {
    if (-not (Get-Command oh-my-posh -ErrorAction Ignore)) {
        Write-Warning 'Oh My Posh is not installed: run the oh-my-posh setup step, or keep the prompt you have.'
        return
    }
    Update-WingetPackage JanDeDobbeleer.OhMyPosh
}
Set-Alias update-omp Update-OhMyPosh
