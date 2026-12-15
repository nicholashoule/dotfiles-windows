# homeskillet
# Documentation: Installing in homeskillet's docs/windows.md, and `homeskillet help`.
# homeskillet writes its own completion script, so commands, options, setup step
# names, and installed versions always match the installed version. It needs
# PowerShell 7.3 or later, which passes the empty word after a space. In
# interactive sessions only, the first Tab after homeskillet loads the script,
# which replaces the stand-in registered here, so a session that never completes
# homeskillet does not wait for it. The script runs only if homeskillet produced
# it successfully; a homeskillet too old to have the completion command offers
# nothing.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingInvokeExpression', '',
    Justification = 'homeskillet documents loading its generated completion with Invoke-Expression')]
param()

if ((Get-Module PSReadLine) -and $PSVersionTable.PSVersion -ge [version]'7.3' -and
    (Get-Command homeskillet -CommandType Application -ErrorAction Ignore)) {
    Register-ArgumentCompleter -Native -CommandName homeskillet, homeskillet.exe -ScriptBlock {
        # The arguments are the word, the command's syntax tree, and the cursor.
        # A homeskillet that cannot start throws; Tab then offers nothing.
        $script = try { homeskillet completion pwsh 2>$null } catch { $null }
        if ($LASTEXITCODE -ne 0 -or -not $script) { return }
        $script | Out-String | Invoke-Expression
        # Complete the same line again, now with homeskillet's own completer.
        $line = $args[1].Extent.StartScriptPosition.GetFullScript()
        [System.Management.Automation.CommandCompletion]::CompleteInput($line, $args[2], $null).CompletionMatches
    }
}
