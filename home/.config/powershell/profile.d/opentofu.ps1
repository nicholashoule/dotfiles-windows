# OpenTofu
# https://opentofu.org/docs/cli/commands/#shell-tab-completion
# Completion in interactive sessions: tofu answers for the command line in COMP_LINE, as it does for bash, run only when
# Tab is pressed.
if ((Get-Module PSReadLine) -and (Get-Command tofu -ErrorAction Ignore)) {
    Register-ArgumentCompleter -Native -CommandName tofu -ScriptBlock {
        # The arguments are the word, the command line, and the cursor position.
        $line = "$($args[1])"
        if (-not $args[0]) { $line += ' ' }
        $env:COMP_LINE, $env:COMP_POINT = $line, $line.Length
        try { $found = tofu 2>$null } finally { Remove-Item Env:COMP_LINE, Env:COMP_POINT -ErrorAction Ignore }
        $found | ForEach-Object { [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_) }
    }
}
