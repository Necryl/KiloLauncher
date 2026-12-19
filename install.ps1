[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA 'KiloLauncher'),
    [string]$Repo = 'Necryl/KiloLauncher',
    [string]$Branch = 'main',
    [switch]$NoDesktopShortcut,
    [switch]$SkipFlowRestart,
    [switch]$NoPrereqInstall,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'

function Write-Step {
    param([string]$Message)
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Write-Success {
    param([string]$Message)
    Write-Host "  [ok] $Message" -ForegroundColor Green
}

function Write-Notice {
    param([string]$Message)
    Write-Host "  [!] $Message" -ForegroundColor Yellow
}

function Test-CommandExists {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue | Select-Object -First 1)
}

function Get-PwshPath {
    try {
        $current = (Get-Process -Id $PID -ErrorAction Stop).Path
        if ($current -and (Test-Path -LiteralPath $current) -and ([System.IO.Path]::GetFileName($current) -ieq 'pwsh.exe')) {
            return $current
        }
    } catch {}

    $command = Get-Command pwsh.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    return $null
}

function Find-EverythingExe {
    $command = Get-Command Everything.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }

    $candidates = @()
    if ($env:ProgramFiles) { $candidates += (Join-Path $env:ProgramFiles 'Everything\Everything.exe') }
    if (${env:ProgramFiles(x86)}) { $candidates += (Join-Path ${env:ProgramFiles(x86)} 'Everything\Everything.exe') }
    if ($env:LOCALAPPDATA) { $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\Everything\Everything.exe') }
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate)) { return $candidate }
    }

    try {
        $process = Get-Process -Name 'Everything' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($process -and $process.Path -and (Test-Path -LiteralPath $process.Path)) { return $process.Path }
    } catch {}

    return $null
}

function Find-KiloCommand {
    $command = Get-Command kilo -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }

    $candidates = @(
        (Join-Path $env:USERPROFILE '.bun\bin\kilo.exe')
        (Join-Path $env:APPDATA 'npm\kilo.cmd')
    )
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate)) { return $candidate }
    }

    return $null
}

function Install-EverythingIfMissing {
    $everythingExe = Find-EverythingExe
    if ($everythingExe) {
        Write-Success "Everything found at $everythingExe"
        return
    }

    Write-Notice 'Everything is not installed.'
    if ($NoPrereqInstall) {
        Write-Notice 'Install it from https://www.voidtools.com/downloads/ and keep it running in the background.'
        return
    }

    if (Test-CommandExists 'winget') {
        $answer = Read-Host 'Install Everything now with winget? [Y/n]'
        if ($answer -notmatch '^(n|no)$') {
            Write-Step 'Installing Everything (voidtools.Everything)'
            & winget install --id voidtools.Everything -e --source winget --accept-package-agreements --accept-source-agreements
            if (Find-EverythingExe) {
                Write-Success 'Everything installed.'
                return
            }
            Write-Notice 'winget finished but Everything was not detected. You may need to install it manually.'
        }
    }

    Write-Notice 'Install Everything from https://www.voidtools.com/downloads/ and keep it running in the background.'
}

function Install-KiloCliIfMissing {
    $kiloPath = Find-KiloCommand
    if ($kiloPath) {
        Write-Success "Kilo CLI found at $kiloPath"
        return
    }

    Write-Notice 'The Kilo CLI ("kilo") is not installed.'
    if ($NoPrereqInstall) {
        Write-Notice 'Install it with: npm install -g @kilocode/cli'
        return
    }

    if (Test-CommandExists 'npm') {
        $answer = Read-Host 'Install the Kilo CLI now with npm? [Y/n]'
        if ($answer -notmatch '^(n|no)$') {
            Write-Step 'Installing Kilo CLI (@kilocode/cli)'
            & npm install -g @kilocode/cli
            if ($LASTEXITCODE -eq 0) {
                Write-Success 'Kilo CLI installed.'
                return
            }
            Write-Notice "npm install exited with code $LASTEXITCODE."
        }
    } else {
        Write-Notice 'npm was not found on PATH.'
    }

    Write-Notice 'Install the Kilo CLI with: npm install -g @kilocode/cli'
    Write-Notice 'More info: https://kilo.ai/docs/code-with-ai/platforms/cli'
}

function Install-Files {
    param([string]$Destination)

    $files = @('KiloLauncher.ps1', 'Everything.dll', 'icon.ico')
    $localSource = $null
    if ($PSScriptRoot -and (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'KiloLauncher.ps1'))) {
        $localSource = $PSScriptRoot
    }

    New-Item -ItemType Directory -Path $Destination -Force | Out-Null

    foreach ($file in $files) {
        $target = Join-Path $Destination $file
        $localFile = if ($localSource) { Join-Path $localSource $file } else { $null }

        if ($localFile -and (Test-Path -LiteralPath $localFile)) {
            if ([System.IO.Path]::GetFullPath($localFile) -ieq [System.IO.Path]::GetFullPath($target)) {
                Write-Success "$file already in place"
                continue
            }
            Copy-Item -LiteralPath $localFile -Destination $target -Force
            Write-Success "Installed $file"
            continue
        }

        $url = "https://raw.githubusercontent.com/$Repo/$Branch/$file"
        $previousProgress = $ProgressPreference
        $ProgressPreference = 'SilentlyContinue'
        try {
            Write-Step "Downloading $file"
            Invoke-WebRequest -Uri $url -OutFile $target -ErrorAction Stop
        } catch {
            throw "Failed to download $file from $url - $($_.Exception.Message)"
        } finally {
            $ProgressPreference = $previousProgress
        }

        if (-not (Test-Path -LiteralPath $target)) {
            throw "Downloaded file is missing: $target"
        }
        if ((Get-Item -LiteralPath $target).Length -eq 0) {
            throw "Downloaded file is empty: $target"
        }
        Write-Success "Installed $file"
    }
}

function New-Shortcut {
    param(
        [Parameter(Mandatory)][string]$ShortcutPath,
        [Parameter(Mandatory)][string]$TargetPath,
        [string]$Arguments = '',
        [string]$WorkingDirectory,
        [string]$Description,
        [string]$IconLocation
    )

    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($ShortcutPath)
    $shortcut.TargetPath = $TargetPath
    $shortcut.Arguments = $Arguments
    if ($WorkingDirectory) { $shortcut.WorkingDirectory = $WorkingDirectory }
    if ($Description) { $shortcut.Description = $Description }
    if ($IconLocation) { $shortcut.IconLocation = $IconLocation }
    $shortcut.WindowStyle = 1
    $shortcut.Save()
}

function Update-FlowLauncherIndex {
    $flow = Get-Process Flow.Launcher -ErrorAction SilentlyContinue | Select-Object -First 1
    $flowPath = if ($flow) { $flow.Path } else { $null }

    $flowSettingsRoot = Join-Path $env:APPDATA 'FlowLauncher'
    if (-not $flow -and -not (Test-Path -LiteralPath $flowSettingsRoot)) {
        return
    }

    Write-Step 'Refreshing Flow Launcher index'

    if ($flow) {
        Stop-Process -Id $flow.Id -Force
        Start-Sleep -Milliseconds 800
    }

    $programSettings = Join-Path $env:APPDATA 'FlowLauncher\Settings\Plugins\Flow.Launcher.Plugin.Program\Settings.json'
    if (Test-Path -LiteralPath $programSettings) {
        $raw = Get-Content -LiteralPath $programSettings -Raw
        $staleTime = (Get-Date).AddDays(-2).ToString('o')
        $raw = $raw -replace '"LastIndexTime":\s*"[^"]*"', ('"LastIndexTime": "' + $staleTime + '"')
        Set-Content -LiteralPath $programSettings -Value $raw -NoNewline -Encoding UTF8
    }

    if ($flowPath -and (Test-Path -LiteralPath $flowPath)) {
        Start-Process -FilePath $flowPath

        $cachePath = Join-Path $env:APPDATA 'FlowLauncher\Cache\Plugins\Flow.Launcher.Plugin.Program\Win32.cache'
        $indexed = $false
        for ($attempt = 0; $attempt -lt 40; $attempt++) {
            Start-Sleep -Milliseconds 500
            if (Test-Path -LiteralPath $cachePath) {
                try {
                    $text = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($cachePath))
                    if ($text -like '*Kilo Launcher*') {
                        $indexed = $true
                        break
                    }
                } catch {}
            }
        }

        if ($indexed) {
            Write-Success 'Restarted Flow Launcher; Kilo Launcher is indexed.'
        } else {
            Write-Success 'Restarted Flow Launcher; indexing may still be running in the background.'
        }
    }
}

function Invoke-Uninstall {
    param(
        [string]$Destination,
        [string[]]$ShortcutPaths
    )

    Write-Step 'Uninstalling Kilo Launcher'

    foreach ($path in $ShortcutPaths) {
        if (Test-Path -LiteralPath $path) {
            Remove-Item -LiteralPath $path -Force
            Write-Success "Removed $path"
        }
    }

    if (Test-Path -LiteralPath $Destination) {
        Remove-Item -LiteralPath $Destination -Recurse -Force
        Write-Success "Removed $Destination"
    }

    Write-Host ''
    Write-Host 'Kilo Launcher has been uninstalled.' -ForegroundColor Green
}

function Invoke-Installer {
    if ($PSVersionTable.PSVersion.Major -lt 7) {
        throw "Kilo Launcher requires PowerShell 7 or newer. Install it with 'winget install --id Microsoft.PowerShell --source winget' and run this installer from PowerShell 7 (pwsh)."
    }

    $startMenuShortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Kilo Launcher.lnk'
    $desktopShortcut = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Kilo Launcher.lnk'

    if ($Uninstall) {
        Invoke-Uninstall -Destination $InstallDir -ShortcutPaths @($startMenuShortcut, $desktopShortcut)
        return
    }

    Write-Host ''
    Write-Host 'Kilo Launcher installer' -ForegroundColor Cyan
    Write-Host ''

    Write-Step 'Checking prerequisites'
    Install-EverythingIfMissing
    Install-KiloCliIfMissing

    Write-Step 'Installing files'
    Install-Files -Destination $InstallDir

    $scriptPath = Join-Path $InstallDir 'KiloLauncher.ps1'
    if (-not (Test-Path -LiteralPath $scriptPath)) {
        throw "KiloLauncher.ps1 was not installed to $scriptPath"
    }

    $pwshPath = Get-PwshPath
    if (-not $pwshPath) {
        throw 'Could not locate pwsh.exe (PowerShell 7).'
    }

    Write-Step 'Creating shortcuts'
    $shortcutArgs = "-NoLogo -NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`""
    $shortcutDescription = 'Search a folder with Everything and launch kilo there'
    $iconPath = Join-Path $InstallDir 'icon.ico'
    $iconLocation = if (Test-Path -LiteralPath $iconPath) { "$iconPath,0" } else { "$pwshPath,0" }

    New-Shortcut -ShortcutPath $startMenuShortcut -TargetPath $pwshPath -Arguments $shortcutArgs -WorkingDirectory $InstallDir -Description $shortcutDescription -IconLocation $iconLocation
    Write-Success "Start Menu shortcut: $startMenuShortcut"

    if (-not $NoDesktopShortcut) {
        New-Shortcut -ShortcutPath $desktopShortcut -TargetPath $pwshPath -Arguments $shortcutArgs -WorkingDirectory $InstallDir -Description $shortcutDescription -IconLocation $iconLocation
        Write-Success "Desktop shortcut: $desktopShortcut"
    }

    if (-not $SkipFlowRestart) {
        Update-FlowLauncherIndex
    }

    Write-Host ''
    Write-Host 'Kilo Launcher is installed.' -ForegroundColor Green
    Write-Host "  Files: $InstallDir"
    Write-Host '  Launch "Kilo Launcher" from the Start Menu or Desktop.'
    Write-Host '  To uninstall, run this script again with -Uninstall.'
}

if ($MyInvocation.InvocationName -ne '.') {
    $failed = $false
    try {
        Invoke-Installer
    } catch {
        $failed = $true
        Write-Host ''
        Write-Host "Install failed: $($_.Exception.Message)" -ForegroundColor Red
    }

    if ($failed -and $PSCommandPath) {
        exit 1
    }
}
