# Go
# https://pkg.go.dev/cmd/go#hdr-Environment_variables
# A toolchain from install-go.ps1 lives in $HOME\.local\share\go (or GO_INSTALL_DIR) and goes first on PATH, ahead of
# one Go's installer put on the saved PATH. GOBIN, or else the first GOPATH entry's bin, where `go install` puts
# programs, is appended; relative paths are ignored. Set GOBIN, GOPATH, and other settings with `go env -w`, which Go
# saves outside this repository. These are read as Go reads them, the environment first and then the file `go env -w`
# writes (GOENV, or go\env in APPDATA), because starting go to ask would slow every new session. Go's telemetry (Go
# 1.23+) has no environment switch, so it is turned off with `go telemetry off`, which runs only while the mode file Go
# saves does not already say off. A go that does not run is ignored, so a broken toolchain cannot break the profile. It
# runs with GOTOOLCHAIN=local, so a go.mod in the directory the session starts in cannot make go switch to, and
# download, another toolchain at startup.
$goBin = Join-Path ($(if ($env:GO_INSTALL_DIR) { $env:GO_INSTALL_DIR } else { Join-Path $HOME '.local/share/go' })) 'bin'
if ((Test-Path -LiteralPath (Join-Path $goBin 'go.exe') -PathType Leaf) -and
    ($env:PATH -split [System.IO.Path]::PathSeparator) -notcontains $goBin) {
    $env:PATH = $goBin + [System.IO.Path]::PathSeparator + $env:PATH
}
if (Get-Command go -CommandType Application -ErrorAction Ignore) {
    $goSaved = @{}
    $goEnvFile = if ($env:GOENV) { $env:GOENV } elseif ($env:APPDATA) { Join-Path $env:APPDATA 'go/env' }
    if ($goEnvFile -and $goEnvFile -ne 'off' -and (Test-Path -LiteralPath $goEnvFile -PathType Leaf)) {
        foreach ($goLine in Get-Content -LiteralPath $goEnvFile -ErrorAction Ignore) {
            $goName, $goValue = $goLine -split '=', 2
            if ($goName -in 'GOBIN', 'GOPATH') { $goSaved[$goName] = $goValue }
        }
    }
    $goTools = if ($env:GOBIN) { $env:GOBIN } elseif ($goSaved['GOBIN']) { $goSaved['GOBIN'] } else {
        $goPath = if ($env:GOPATH) { $env:GOPATH } elseif ($goSaved['GOPATH']) { $goSaved['GOPATH'] } else { Join-Path $HOME 'go' }
        $goPath = ($goPath -split [System.IO.Path]::PathSeparator)[0]
        if ($goPath) { Join-Path $goPath 'bin' }
    }
    if ($goTools -and [System.IO.Path]::IsPathRooted($goTools) -and
        ($env:PATH -split [System.IO.Path]::PathSeparator) -notcontains $goTools) {
        $env:PATH = $env:PATH + [System.IO.Path]::PathSeparator + $goTools
    }
    $goMode = if ($env:APPDATA) {
        Get-Content -LiteralPath (Join-Path $env:APPDATA 'go/telemetry/mode') -TotalCount 1 -ErrorAction Ignore
    }
    if ([string]$goMode -notmatch '^off\b') {
        $goToolchain = $env:GOTOOLCHAIN
        $env:GOTOOLCHAIN = 'local'
        try { go telemetry off 2>$null | Out-Null } catch { $null = $_ } finally { $env:GOTOOLCHAIN = $goToolchain }
    }
}
Remove-Variable goBin, goSaved, goEnvFile, goLine, goName, goValue, goTools, goPath, goMode, goToolchain -ErrorAction Ignore

# Completion in interactive sessions, for go's commands and those of go help, mod, telemetry, and work; anything else
# completes as a file name. Go writes none.
if ((Get-Module PSReadLine) -and (Get-Command go -CommandType Application -ErrorAction Ignore)) {
    Register-ArgumentCompleter -Native -CommandName go -ScriptBlock {
        # The arguments are the word, the command's syntax tree, and the cursor.
        $word, $cursor = $args[0], $args[2]
        $commands = -split 'bug build clean doc env fix fmt generate get help install list mod run telemetry test tool version vet work'
        $before = @($args[1].CommandElements | Select-Object -Skip 1 | Where-Object { $_.Extent.EndOffset -lt $cursor })
        $found = switch ("$($before.Count) $($before[0])") {
            '0 ' { $commands }
            '1 help' { $commands }
            '1 mod' { -split 'download edit graph init tidy vendor verify why' }
            '1 telemetry' { -split 'local off on' }
            '1 work' { -split 'edit init sync use vendor' }
        }
        $found | Where-Object { $_.StartsWith($word) } | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
        }
    }
}
