# Python with uv
# https://docs.astral.sh/uv/reference/environment/
# uv installs Python, runs scripts and tools, and manages projects, so nothing
# else here installs Python. The python setup step puts uv's python and python3
# in $HOME\.local\bin, ahead of the placeholders Windows keeps for the Microsoft
# Store. Set uv's own variables, such as UV_PYTHON_PREFERENCE, in local.ps1.
# uv and uvx write their own completion scripts, which are long, so in interactive
# sessions the first Tab after each loads its script, which replaces the stand-in
# registered here. A script runs only if its command produced it successfully.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingInvokeExpression', '',
    Justification = 'uv documents loading its generated completion with Invoke-Expression')]
param()

if ((Get-Module PSReadLine) -and (Get-Command uv -ErrorAction Ignore)) {
    Register-ArgumentCompleter -Native -CommandName uv, uvx -ScriptBlock {
        # The arguments are the word, the command's syntax tree, and the cursor.
        # A uv that cannot start throws; Tab then offers nothing.
        $script = try {
            if ($args[1].GetCommandName() -eq 'uvx') {
                uvx --generate-shell-completion powershell 2>$null
            } else {
                uv generate-shell-completion powershell 2>$null
            }
        } catch { $null }
        if ($LASTEXITCODE -ne 0 -or -not $script) { return }
        $script | Out-String | Invoke-Expression
        # Complete the same line again, now with uv's own completer.
        $line = $args[1].Extent.StartScriptPosition.GetFullScript()
        [System.Management.Automation.CommandCompletion]::CompleteInput($line, $args[2], $null).CompletionMatches
    }
}

# Update-Uv upgrades the uv that runs: with winget when winget installed it, and
# otherwise with uv's own updater, which only its standalone
# installer's copy accepts.
function Update-Uv {
    $uv = Get-Command uv -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $uv) {
        Write-Warning 'uv is not installed: run install-tools.ps1, which installs it with winget.'
    } elseif ($uv.Source -match '[\\/]WinGet[\\/]') {
        Update-WingetPackage astral-sh.uv
    } else {
        uv self update
    }
}
