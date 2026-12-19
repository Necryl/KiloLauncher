#requires -Version 7.0
[CmdletBinding()]
param(
    [string]$InitialQuery = ''
)

$ErrorActionPreference = 'Stop'

$script:EverythingDllPath = Join-Path $PSScriptRoot 'Everything.dll'
$script:MaxResults = 12
$script:Esc = [char]27

if (-not ('KiloLauncher.EverythingSdk' -as [type])) {
    if (-not (Test-Path -LiteralPath $script:EverythingDllPath)) {
        throw "Everything.dll not found at $script:EverythingDllPath"
    }

    $sdkSource = @"
using System;
using System.Runtime.InteropServices;
using System.Text;

namespace KiloLauncher
{
    public static class EverythingSdk
    {
        private const string Dll = @"$script:EverythingDllPath";

        [DllImport(Dll, CharSet = CharSet.Unicode)]
        public static extern void Everything_SetSearchW(string lpString);

        [DllImport(Dll)]
        public static extern void Everything_SetMax(uint dwMaxResults);

        [DllImport(Dll)]
        public static extern void Everything_SetRequestFlags(uint dwRequestFlags);

        [DllImport(Dll)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool Everything_QueryW([MarshalAs(UnmanagedType.Bool)] bool bWait);

        [DllImport(Dll)]
        public static extern uint Everything_GetLastError();

        [DllImport(Dll)]
        public static extern uint Everything_GetNumResults();

        [DllImport(Dll)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool Everything_IsFolderResult(uint dwIndex);

        [DllImport(Dll, CharSet = CharSet.Unicode)]
        public static extern uint Everything_GetResultFullPathNameW(uint dwIndex, StringBuilder lpString, uint nMaxCount);

        [DllImport(Dll)]
        public static extern void Everything_Reset();
    }
}
"@
    Add-Type -TypeDefinition $sdkSource -Language CSharp
}

function Test-EverythingQuery {
    try {
        [KiloLauncher.EverythingSdk]::Everything_Reset()
        [KiloLauncher.EverythingSdk]::Everything_SetSearchW('folder:')
        [KiloLauncher.EverythingSdk]::Everything_SetMax(1)
        [KiloLauncher.EverythingSdk]::Everything_SetRequestFlags(4)
        return [KiloLauncher.EverythingSdk]::Everything_QueryW($true)
    } catch {
        return $false
    }
}

function Find-EverythingExe {
    $command = Get-Command Everything.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }

    $candidates = [System.Collections.Generic.List[string]]::new()
    if ($env:ProgramFiles) { $candidates.Add((Join-Path $env:ProgramFiles 'Everything\Everything.exe')) }
    if (${env:ProgramFiles(x86)}) { $candidates.Add((Join-Path ${env:ProgramFiles(x86)} 'Everything\Everything.exe')) }
    if ($env:LOCALAPPDATA) { $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\Everything\Everything.exe')) }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }

    try {
        $process = Get-Process -Name 'Everything' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($process -and $process.Path -and (Test-Path -LiteralPath $process.Path)) { return $process.Path }
    } catch {}

    $uninstallRoots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($root in $uninstallRoots) {
        try {
            $entry = Get-ItemProperty -Path $root -ErrorAction SilentlyContinue |
                Where-Object { $_.DisplayName -like 'Everything*' -and $_.InstallLocation } |
                Select-Object -First 1
            if ($entry) {
                $candidate = Join-Path $entry.InstallLocation 'Everything.exe'
                if (Test-Path -LiteralPath $candidate) { return $candidate }
            }
        } catch {}
    }

    return $null
}

function Initialize-Everything {
    if (Test-EverythingQuery) { return $true }

    $everythingExe = Find-EverythingExe
    if ($everythingExe) {
        Start-Process -FilePath $everythingExe -ArgumentList '-startup' -ErrorAction SilentlyContinue
        for ($attempt = 0; $attempt -lt 20; $attempt++) {
            Start-Sleep -Milliseconds 250
            if (Test-EverythingQuery) { return $true }
        }
    }
    return $false
}

function Get-EverythingFolders {
    param(
        [Parameter(Mandatory)]
        [string]$Query,
        [int]$MaxResults = 12
    )

    [KiloLauncher.EverythingSdk]::Everything_Reset()
    [KiloLauncher.EverythingSdk]::Everything_SetSearchW('folder: ' + $Query.Trim())
    [KiloLauncher.EverythingSdk]::Everything_SetMax([uint32]$MaxResults)
    [KiloLauncher.EverythingSdk]::Everything_SetRequestFlags(4)

    if (-not [KiloLauncher.EverythingSdk]::Everything_QueryW($true)) {
        $errorCode = [KiloLauncher.EverythingSdk]::Everything_GetLastError()
        throw "Everything search failed (error $errorCode)."
    }

    $count = [KiloLauncher.EverythingSdk]::Everything_GetNumResults()
    $results = [System.Collections.Generic.List[string]]::new()
    $buffer = [System.Text.StringBuilder]::new(1024)

    for ($i = 0; $i -lt $count; $i++) {
        if (-not [KiloLauncher.EverythingSdk]::Everything_IsFolderResult([uint32]$i)) { continue }
        [void][KiloLauncher.EverythingSdk]::Everything_GetResultFullPathNameW([uint32]$i, $buffer, 1024)
        $path = $buffer.ToString()
        if ($path) { $results.Add($path) }
    }

    return $results
}

function Show-KiloFolderPicker {
    param([string]$InitialQuery = '')

    $esc = [char]27
    $reset = "$esc[0m"
    $boldCyan = "$esc[1;36m"
    $cyan = "$esc[36m"
    $dim = "$esc[90m"
    $red = "$esc[31m"
    $selectedStyle = "$esc[1;30;46m"

    $query = $InitialQuery
    $selected = 0
    $results = @()
    $searchError = $null
    $needsSearch = $true
    $needsRender = $true

    try { [Console]::Clear() } catch {}
    try { [Console]::CursorVisible = $false } catch {}

    try {
        while ($true) {
            if ($needsSearch) {
                if ($query.Length -gt 0) {
                    try {
                        $results = @(Get-EverythingFolders -Query $query -MaxResults $script:MaxResults)
                        $searchError = $null
                    } catch {
                        $results = @()
                        $searchError = $_.Exception.Message
                    }
                } else {
                    $results = @()
                    $searchError = $null
                }

                if ($results.Count -eq 0) {
                    $selected = 0
                } elseif ($selected -ge $results.Count) {
                    $selected = $results.Count - 1
                }

                $needsSearch = $false
                $needsRender = $true
            }

            if ($needsRender) {
                $width = 100
                try { $width = [Math]::Max(30, [Console]::WindowWidth - 1) } catch {}

                $lines = [System.Collections.Generic.List[string]]::new()
                $lines.Add("$boldCyan Kilo Launcher$reset")
                $lines.Add("$dim Search folders with Everything  |  Type to search  |  Up/Down select  |  Enter launch  |  Esc cancel$reset")
                $lines.Add("")

                $maxQueryText = $width - 4
                $shownQuery = $query
                if ($shownQuery.Length -gt $maxQueryText) {
                    $shownQuery = [char]0x2026 + $shownQuery.Substring($shownQuery.Length - ($maxQueryText - 1))
                }
                $lines.Add("$boldCyan>$reset $shownQuery${cyan}_${reset}")
                $lines.Add("")

                if ($searchError) {
                    $lines.Add("$red $searchError$reset")
                } elseif ($query.Length -eq 0) {
                    $lines.Add("$dim Start typing to search for a folder...$reset")
                } elseif ($results.Count -eq 0) {
                    $isExistingFolder = $false
                    try {
                        $candidate = $query.Trim().Trim('"')
                        $isExistingFolder = Test-Path -LiteralPath $candidate -PathType Container
                    } catch {}
                    if ($isExistingFolder) {
                        $lines.Add("$dim Press Enter to use the folder path you typed.$reset")
                    } else {
                        $lines.Add("$dim No folders matched. Try fewer or different words.$reset")
                    }
                } else {
                    for ($i = 0; $i -lt $results.Count; $i++) {
                        $line = "  $($i + 1). $($results[$i])"
                        if ($line.Length -gt $width) {
                            $line = $line.Substring(0, $width - 1) + [char]0x2026
                        }
                        if ($i -eq $selected) {
                            $padded = $line.PadRight($width)
                            if ($padded.Length -gt $width) { $padded = $padded.Substring(0, $width) }
                            $lines.Add("$selectedStyle$padded$reset")
                        } else {
                            $lines.Add($line)
                        }
                    }
                }

                $lines.Add("")
                if ($results.Count -gt 0) {
                    if ($results.Count -ge $script:MaxResults) {
                        $lines.Add("$dim Showing first $($script:MaxResults) matches - keep typing to narrow it down$reset")
                    } else {
                        $lines.Add("$dim $($results.Count) folder(s) found$reset")
                    }
                } else {
                    $lines.Add("")
                }

                $sb = [System.Text.StringBuilder]::new()
                [void]$sb.Append("$esc[H")
                foreach ($line in $lines) {
                    [void]$sb.Append($line).Append("$esc[K`n")
                }
                [void]$sb.Append("$esc[J")
                [Console]::Write($sb.ToString())
                $needsRender = $false
            }

            $key = [Console]::ReadKey($true)
            $ctrl = ($key.Modifiers -band [ConsoleModifiers]::Control) -ne 0

            if ($key.Key -eq [ConsoleKey]::Enter) {
                $picked = $null
                if ($results.Count -gt 0) {
                    $picked = $results[$selected]
                } elseif ($query.Length -gt 0) {
                    try {
                        $candidate = $query.Trim().Trim('"')
                        if (Test-Path -LiteralPath $candidate -PathType Container) {
                            $picked = (Resolve-Path -LiteralPath $candidate).ProviderPath
                        }
                    } catch {}
                }

                if ($picked) { return $picked }
                [Console]::Beep()
                continue
            }

            if ($key.Key -eq [ConsoleKey]::Escape -or ($ctrl -and $key.Key -eq [ConsoleKey]::C)) {
                return $null
            }

            if ($key.Key -eq [ConsoleKey]::UpArrow) {
                if ($results.Count -gt 0) {
                    $selected = if ($selected -le 0) { $results.Count - 1 } else { $selected - 1 }
                    $needsRender = $true
                }
                continue
            }

            if ($key.Key -eq [ConsoleKey]::DownArrow) {
                if ($results.Count -gt 0) {
                    $selected = if ($selected -ge ($results.Count - 1)) { 0 } else { $selected + 1 }
                    $needsRender = $true
                }
                continue
            }

            if ($key.Key -eq [ConsoleKey]::Backspace) {
                if ($query.Length -gt 0) {
                    $query = $query.Substring(0, $query.Length - 1)
                    $selected = 0
                    $needsSearch = $true
                }
                continue
            }

            if ($ctrl -and $key.Key -eq [ConsoleKey]::U) {
                if ($query.Length -gt 0) {
                    $query = ''
                    $selected = 0
                    $needsSearch = $true
                }
                continue
            }

            if ($ctrl -and $key.Key -eq [ConsoleKey]::V) {
                try {
                    $clip = Get-Clipboard -Raw -ErrorAction Stop
                    if ($clip) {
                        $clip = ($clip -replace '[\r\n]+', ' ').Trim().Trim('"')
                        if ($clip) {
                            $query += $clip
                            $selected = 0
                            $needsSearch = $true
                        }
                    }
                } catch {}
                continue
            }

            if (-not [char]::IsControl($key.KeyChar)) {
                $query += $key.KeyChar
                $selected = 0
                $needsSearch = $true
            }
        }
    } finally {
        try { [Console]::CursorVisible = $true } catch {}
    }
}

function Find-KiloCommand {
    $command = Get-Command kilo -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }

    $fallbacks = @(
        (Join-Path $env:USERPROFILE '.bun\bin\kilo.exe')
        (Join-Path $env:APPDATA 'npm\kilo.cmd')
    )
    foreach ($fallback in $fallbacks) {
        if (Test-Path -LiteralPath $fallback) { return $fallback }
    }
    return $null
}

function Invoke-KiloLauncher {
    param([string]$InitialQuery = '')

    try { $Host.UI.RawUI.WindowTitle = 'Kilo Launcher' } catch {}

    [Console]::Clear()
    Write-Host 'Kilo Launcher' -ForegroundColor Cyan
    Write-Host 'Starting Everything search...' -ForegroundColor DarkGray

    if (Initialize-Everything) {
        $folder = Show-KiloFolderPicker -InitialQuery $InitialQuery
        if (-not $folder) { return }
    } else {
        [Console]::Clear()
        Write-Host 'Kilo Launcher' -ForegroundColor Cyan
        Write-Host ''
        Write-Host 'Everything could not be reached. Make sure Everything is installed and running.' -ForegroundColor Yellow
        Write-Host ''
        $manual = Read-Host 'Enter a folder path (leave blank to cancel)'
        if ([string]::IsNullOrWhiteSpace($manual)) { return }
        $manual = $manual.Trim().Trim('"')
        if (-not (Test-Path -LiteralPath $manual -PathType Container)) {
            Write-Host "Not a folder: $manual" -ForegroundColor Red
            Read-Host 'Press Enter to close'
            return
        }
        $folder = (Resolve-Path -LiteralPath $manual).ProviderPath
    }

    $kiloPath = Find-KiloCommand
    if (-not $kiloPath) {
        Write-Host ''
        Write-Host 'The "kilo" command was not found on PATH.' -ForegroundColor Red
        Read-Host 'Press Enter to close'
        return
    }

    try { [Console]::CursorVisible = $true } catch {}
    try { [Console]::Clear() } catch {}
    Write-Host 'Kilo Launcher' -ForegroundColor Cyan
    Write-Host "Folder: $folder"
    Write-Host 'Starting kilo...' -ForegroundColor DarkGray

    Set-Location -LiteralPath $folder
    try {
        & $kiloPath
    } catch {
        Write-Host "Failed to start kilo: $($_.Exception.Message)" -ForegroundColor Red
        Read-Host 'Press Enter to close'
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        Invoke-KiloLauncher -InitialQuery $InitialQuery
    } catch {
        Write-Host ''
        Write-Host "Kilo Launcher error: $($_.Exception.Message)" -ForegroundColor Red
        Read-Host 'Press Enter to close'
    }
    exit 0
}
