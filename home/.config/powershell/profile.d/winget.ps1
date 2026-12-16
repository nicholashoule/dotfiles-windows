# winget
# https://learn.microsoft.com/windows/package-manager/winget/tab-completion
# Completion in interactive sessions, as Microsoft documents it: winget answers through `winget complete`, run only when
# Tab is pressed. The arguments are the word, the command line, and the cursor position.
if ((Get-Module PSReadLine) -and (Get-Command winget -ErrorAction Ignore)) {
    Register-ArgumentCompleter -Native -CommandName winget -ScriptBlock {
        winget complete --word "$($args[0])" --commandline "$($args[1])" --position $args[2] 2>$null | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
        }
    }
}
