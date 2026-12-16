# Git
# https://git-scm.com/docs/git
# Completion in interactive sessions, for commands, aliases, long options, and branches and tags. Git for Windows
# completes only in its own bash, so this asks git for the same lists, run only when Tab is pressed; anything else
# completes as a file name.
if ((Get-Module PSReadLine) -and (Get-Command git -ErrorAction Ignore)) {
    Register-ArgumentCompleter -Native -CommandName git -ScriptBlock {
        # The arguments are the word, the command's syntax tree, and the cursor.
        $word, $cursor = $args[0], $args[2]
        $command = $args[1].CommandElements | Select-Object -Skip 1 |
            Where-Object { $_.Extent.EndOffset -lt $cursor -and "$_" -notlike '-*' } | Select-Object -First 1
        $command = "$command"
        if ($command) {
            # An alias completes as its command, unless it runs a shell command.
            $alias = git config --get "alias.$command" 2>$null
            if ($alias -and $alias -notlike '!*') { $command = ($alias -split ' ')[0] }
        }
        $found = if (-not $command) {
            git '--list-cmds=list-mainporcelain,others,nohelpers,alias,list-complete,config' 2>$null
        } elseif ($word -like '-*') {
            # Only these commands can list their options; any other would run.
            if ((git --list-cmds=parseopt) -split ' ' -contains $command) {
                (git $command --git-completion-helper 2>$null) -split ' '
            }
        } elseif ($command -in 'branch', 'checkout', 'cherry-pick', 'diff', 'log', 'merge', 'rebase', 'reset', 'show', 'switch', 'tag') {
            git for-each-ref --format='%(refname:short)' refs/heads refs/tags refs/remotes 2>$null
        }
        $found | Where-Object { $_ -and $_ -ne '--' -and $_.StartsWith($word) } | Sort-Object -Unique | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
        }
    }
}
