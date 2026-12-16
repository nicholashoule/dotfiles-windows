# Completion helper for the other snippets and local.ps1; this file loads first.
# https://learn.microsoft.com/powershell/module/microsoft.powershell.core/register-argumentcompleter

# Register-LazyCompletion COMMAND { GENERATOR } completes COMMAND with the script
# GENERATOR prints, such as { kubectl completion powershell }, run on the first Tab after COMMAND instead of in every
# new session. It does nothing without COMMAND or outside an interactive session. The script runs only if its generator
# succeeded, in a module of its own, which keeps the functions it defines for later Tabs.
function Register-LazyCompletion {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Generator',
        Justification = 'The completer registered here runs it, which the analyzer does not follow')]
    param([Parameter(Mandatory)][string]$Command, [Parameter(Mandatory)][scriptblock]$Generator)
    if (-not (Get-Module PSReadLine) -or -not (Get-Command $Command -CommandType Application -ErrorAction Ignore)) { return }
    $state = @{ Loaded = $false }
    Register-ArgumentCompleter -Native -CommandName $Command -ScriptBlock {
        # The arguments are the word, the command's syntax tree, and the cursor. A command that cannot start throws; Tab
        # then offers file names.
        if ($state.Loaded) { return }
        $script = try { & $Generator 2>$null } catch { $null }
        if ($LASTEXITCODE -ne 0 -or -not $script) { return }
        $state.Loaded = $true
        $null = New-Module -ScriptBlock ([scriptblock]::Create(($script | Out-String)))
        # Complete the same line again, now with the command's own completer.
        $line = $args[1].Extent.StartScriptPosition.GetFullScript()
        [System.Management.Automation.CommandCompletion]::CompleteInput($line, $args[2], $null).CompletionMatches
    }.GetNewClosure()
}
