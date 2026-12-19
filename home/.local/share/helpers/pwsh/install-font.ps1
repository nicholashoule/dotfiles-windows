# Install a font for the current user: the Meslo Nerd Font, a winget font package, or your own files.
# Author: Nicholas Houle (https://github.com/nicholashoule)
#
# Usage: install-font.ps1 [-Id PACKAGE | -Path FILE[,FILE...]] [-DryRun]
#
# By default, downloads the Meslo Nerd Font, whose icons prompts such as Oh My Posh and Starship show, from the latest
# Nerd Fonts release, checks it against the release's SHA-256, and installs the MesloLGM faces the Windows Terminal
# fragment uses. -Id installs a package from winget's font source, which holds few fonts so far and not Meslo: `winget
# search --source winget-font ""` lists them. -Path installs those .ttf, .otf, or .ttc files. Files are copied into your
# own fonts folder and registered under HKCU, as Settings does, so nothing needs administrator rights; C:\Windows\Fonts
# and HKLM, for every user, would. A font already there is left alone. -DryRun only reports. INSTALL_FONT_DIR, empty by
# default, names a folder to copy into without registering (for testing).
# Exit status: 0 when the fonts are installed, 1 on failure, 2 for usage errors.
# Runs on PowerShell 7 on Windows.
# https://github.com/ryanoasis/nerd-fonts/releases
# Invoke-Main and the functions it calls read these from the script scope, which the analyzer does not follow.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '',
    Justification = 'Invoke-Main reads the parameters')]
[CmdletBinding(PositionalBinding = $false)]
param(
    [string]$Id, [string[]]$Path, [switch]$DryRun, [switch]$Help,
    [Parameter(ValueFromRemainingArguments)] [object[]]$Unexpected
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$ReleaseUrl = 'https://github.com/ryanoasis/nerd-fonts/releases/latest/download'
$Archive = 'Meslo.tar.xz'
$RegistryKey = 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'

# Stop-Helper MESSAGE prints an error message and exits with status 1.
function Stop-Helper {
    param([string]$Message)
    [Console]::Error.WriteLine("install-font.ps1: $Message")
    exit 1
}

# Write-Usage prints the usage line and what the helper does.
function Write-Usage {
    'Usage: install-font.ps1 [-Id PACKAGE | -Path FILE[,FILE...]] [-DryRun]'
    "Installs the Meslo Nerd Font, a package from winget's font source, or the font"
    'FILEs, for this user. -DryRun only reports.'
}

# Stop-Usage MESSAGE prints MESSAGE and the usage to stderr, and exits with status 2.
function Stop-Usage {
    param([string]$Message)
    [Console]::Error.WriteLine("install-font.ps1: $Message")
    Write-Usage | ForEach-Object { [Console]::Error.WriteLine($_) }
    exit 2
}

# Save-ReleaseFile NAME FOLDER downloads NAME from the release into FOLDER.
function Save-ReleaseFile {
    param([string]$Name, [string]$Folder)
    try {
        Invoke-WebRequest -Uri "$ReleaseUrl/$Name" -OutFile (Join-Path $Folder $Name) -SslProtocol Tls12, Tls13 `
            -MaximumRetryCount 3 -RetryIntervalSec 2
    } catch {
        Stop-Helper "could not download $ReleaseUrl/${Name}: $($_.Exception.Message); check your connection, then run this again"
    }
}

# Save-Meslo FOLDER downloads the Meslo Nerd Font into FOLDER, checks it, unpacks its MesloLGM faces, and prints their
# paths.
function Save-Meslo {
    param([string]$Folder)
    Save-ReleaseFile SHA-256.txt $Folder
    $sum = Get-Content -LiteralPath (Join-Path $Folder SHA-256.txt) |
        Where-Object { $_ -match "^([0-9a-f]{64})\s+$([regex]::Escape($Archive))$" } | ForEach-Object { $Matches[1] }
    if (-not $sum) { Stop-Helper "$ReleaseUrl/SHA-256.txt lists no checksum for $Archive" }
    Save-ReleaseFile $Archive $Folder
    $file = Join-Path $Folder $Archive
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $sum) {
        Stop-Helper "$Archive does not match its checksum; nothing was installed"
    }
    # Windows' own tar, since Git's and MSYS2's may lack xz.
    & (Join-Path $env:SystemRoot 'System32\tar.exe') -xf $file -C $Folder 'MesloLGMNerdFont*.ttf'
    if ($LASTEXITCODE -ne 0) { Stop-Helper "could not unpack $Archive; nothing was installed" }
    (Get-ChildItem -LiteralPath $Folder -Filter 'MesloLGMNerdFont*.ttf').FullName
}

# Register-Font FILE tells Windows about FILE, for this user, now and at every sign-in.
function Register-Font {
    param([string]$File)
    $type = if ([System.IO.Path]::GetExtension($File) -eq '.otf') { 'OpenType' } else { 'TrueType' }
    if (-not (Test-Path -LiteralPath $RegistryKey)) { $null = New-Item -Path $RegistryKey -Force }
    $name = "$([System.IO.Path]::GetFileNameWithoutExtension($File)) ($type)"
    $null = New-ItemProperty -LiteralPath $RegistryKey -Name $name -Value $File -PropertyType String -Force
    $null = [Dotfiles.Font]::AddFontResource($File)
}

# Install-FontFile FILE... copies each FILE that is not there yet into the fonts folder, and registers it.
function Install-FontFile {
    param([string[]]$File)
    $folder = if ($env:INSTALL_FONT_DIR) { $env:INSTALL_FONT_DIR } else { Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts' }
    $added = 0
    foreach ($source in $File) {
        $name = Split-Path -Leaf $source
        $target = Join-Path $folder $name
        if (Test-Path -LiteralPath $target) {
            "$name is already installed in $folder"
        } elseif ($DryRun) {
            "Would install $name into $folder"
        } else {
            $null = New-Item -ItemType Directory -Force -Path $folder
            Copy-Item -LiteralPath $source -Destination $target
            if (-not $env:INSTALL_FONT_DIR) {
                if (-not $added) {
                    Add-Type -Namespace Dotfiles -Name Font -MemberDefinition @'
[DllImport("gdi32.dll", CharSet = CharSet.Unicode)] public static extern int AddFontResource(string file);
[DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr w, IntPtr l, uint flags, uint milliseconds, out IntPtr result);
'@
                }
                Register-Font $target
            }
            $added++
        }
    }
    if (-not $added) { return }
    if (-not $env:INSTALL_FONT_DIR) {
        # WM_FONTCHANGE to every window, so programs see the fonts without a new sign-in.
        $result = [IntPtr]::Zero
        $null = [Dotfiles.Font]::SendMessageTimeout([IntPtr]0xFFFF, 0x001D, [IntPtr]::Zero, [IntPtr]::Zero, 2, 1000, [ref]$result)
    }
    "Installed $added font files into $folder; restart open programs to use them"
}

# Invoke-Main installs the package, the files, or the Meslo Nerd Font.
function Invoke-Main {
    if ($Help) {
        Write-Usage
        exit 0
    }
    if ($Unexpected.Count) { Stop-Usage "unexpected argument $($Unexpected -join ' ')" }
    if ($Id -and $Path) { Stop-Usage 'give -Id or -Path, not both' }
    foreach ($file in $Path) {
        if ($file -notmatch '\.(ttf|otf|ttc)$') { Stop-Usage "$file is not a .ttf, .otf, or .ttc font file" }
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { Stop-Helper "$file does not exist; check the path" }
    }
    if ($Id) {
        if (-not (Get-Command winget -ErrorAction Ignore)) {
            Stop-Helper 'winget is not available: install App Installer from the Microsoft Store'
        }
        $arguments = 'install', '--id', $Id, '--exact', '--source', 'winget-font', '--accept-source-agreements', '--accept-package-agreements'
        if ($DryRun) {
            "Would run: winget $arguments"
            return
        }
        winget @arguments
        if ($LASTEXITCODE -ne 0) {
            Stop-Helper "winget could not install $Id; list its fonts with: winget search --source winget-font `"`""
        }
        return
    }
    if (-not $IsWindows -and -not $env:INSTALL_FONT_DIR) { Stop-Helper 'this helper installs fonts on Windows' }
    if ($Path) {
        Install-FontFile @(Resolve-Path -LiteralPath $Path | ForEach-Object ProviderPath)
        return
    }
    $folder = if ($env:INSTALL_FONT_DIR) { $env:INSTALL_FONT_DIR } else { Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts' }
    if (Test-Path -LiteralPath (Join-Path $folder 'MesloLGMNerdFont-Regular.ttf')) {
        "The Meslo Nerd Font is already installed in $folder"
        return
    }
    if ($DryRun) {
        "Would install the Meslo Nerd Font into $folder"
        return
    }
    $temporary = Join-Path ([System.IO.Path]::GetTempPath()) "install-font.$PID"
    try {
        $null = New-Item -ItemType Directory -Path $temporary
        Install-FontFile (Save-Meslo $temporary)
    } finally {
        Remove-Item -LiteralPath $temporary -Recurse -Force -ErrorAction Ignore
    }
}

Invoke-Main
