# Python with uv
# https://docs.astral.sh/uv/reference/environment/
# uv installs Python, runs scripts and tools, and manages projects, so nothing else here installs Python. The python
# setup step puts uv's python and python3 in $HOME\.local\bin, ahead of the placeholders Windows keeps for the Microsoft
# Store. Set uv's own variables, such as UV_PYTHON_PREFERENCE, in local.ps1. The first Tab after uv or uvx loads its
# completion (see 00-completion.ps1).
Register-LazyCompletion uv { uv generate-shell-completion powershell }
Register-LazyCompletion uvx { uvx --generate-shell-completion powershell }

# Update-Uv upgrades the uv that runs: with winget when winget installed it, and otherwise with uv's own updater, which
# only its standalone installer's copy accepts.
function Update-Uv {
    $uv = Get-Command uv -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $uv) {
        Write-Warning 'uv is not installed: run install-packages.ps1, which installs it with winget.'
    } elseif ($uv.Source -match '[\\/]WinGet[\\/]') {
        Update-WingetPackage astral-sh.uv
    } else {
        uv self update
    }
}
