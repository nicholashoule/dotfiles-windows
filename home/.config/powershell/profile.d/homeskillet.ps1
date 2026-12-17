# homeskillet
# Documentation: Installing in homeskillet's docs/windows.md, and `homeskillet help`. homeskillet writes its own
# completion script, so commands, options, setup step names, and installed versions always match the installed version.
# It needs PowerShell 7.3 or later, which passes the empty word after a space. The first Tab after homeskillet loads it
# (see 00-completion.ps1); a homeskillet too old to have the completion command offers nothing.
if ($PSVersionTable.PSVersion -ge [version]'7.3') {
    Register-LazyCompletion homeskillet { homeskillet completion pwsh }
}
