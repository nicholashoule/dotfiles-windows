# PSReadLine
# https://learn.microsoft.com/powershell/module/psreadline/about/about_psreadline
# Line editing, history, and predictions. It runs first because setting EditMode resets every key binding, which would
# undo bindings that later files, such as the Oh My Posh prompt, add. Even setting the mode it already has resets them,
# so it is set only when it differs: when reload runs the profile again, the host's $PROFILE does not add its bindings
# again. A local.ps1 that sets another mode resets them each time. The console loads PSReadLine before profiles only in
# interactive sessions, so this leaves `pwsh -Command` alone.
# Each command is saved to the history file as it runs: a terminal that is killed, as VS Code does when it closes or
# relaunches one, never reaches a save at exit. Predictions come from history and any predictor plugins, as a list when
# the window has room for one (50 columns by 5 rows) and inline otherwise. Tab shows every completion in a menu.
if (Get-Module PSReadLine) {
    $psReadLineView = 'InlineView'
    if ($Host.UI.RawUI.WindowSize.Width -ge 50 -and $Host.UI.RawUI.WindowSize.Height -ge 5) {
        $psReadLineView = 'ListView'
    }
    $psReadLineOptions = @{
        HistorySaveStyle    = 'SaveIncrementally'
        PredictionSource    = 'HistoryAndPlugin'
        PredictionViewStyle = $psReadLineView
        Colors              = @{
            Command   = '#00afff'
            Parameter = '#ffaf00'
            String    = '#5fd700'
        }
    }
    if ((Get-PSReadLineOption).EditMode -ne 'Windows') { $psReadLineOptions.EditMode = 'Windows' }
    Set-PSReadLineOption @psReadLineOptions
    Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
    Remove-Variable psReadLineView, psReadLineOptions -ErrorAction Ignore
}
