# Kilo Launcher

A tiny, keyboard-driven folder picker for the [Kilo CLI](https://kilo.ai/docs/code-with-ai/platforms/cli) on Windows. Search for a project folder with [Everything](https://www.voidtools.com/), pick it, and Kilo starts in that folder.

```
> kilo

  1. C:\Users\you\Projects\my-app
  2. C:\Users\you\Projects\my-api
  3. C:\Users\you\work\website
```

## Requirements

- Windows 10/11 (x64)
- [PowerShell 7+](https://github.com/PowerShell/PowerShell/releases) (`pwsh`)
- [Everything](https://www.voidtools.com/downloads/) installed and able to run in the background
- [Kilo CLI](https://kilo.ai/docs/code-with-ai/platforms/cli) (`kilo`) on your `PATH`

The installer checks for Everything and the Kilo CLI and offers to install any that are missing (via `winget` / `npm`).

## Install

### Setup app

Download `KiloLauncherSetup.exe` from this repository and double-click it. If PowerShell 7 is not installed yet, the setup app offers to install it with `winget`.

When run from a clone, it uses the `install.ps1` next to it; when downloaded on its own, it runs its bundled copy of the installer.

### PowerShell

Or run this in a terminal (PowerShell 7):

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/Necryl/KiloLauncher/main/install.ps1 | iex"
```

The installer will:

1. Copy `KiloLauncher.ps1`, `Everything.dll`, and `icon.ico` to `%LOCALAPPDATA%\KiloLauncher`
2. Add a **Kilo Launcher** shortcut to the Start Menu and Desktop
3. Offer to install Everything / the Kilo CLI if they are missing
4. Restart Flow Launcher to reindex shortcuts if Flow Launcher is installed

### Install from a clone

```powershell
git clone https://github.com/Necryl/KiloLauncher.git
cd KiloLauncher
pwsh -File .\install.ps1
```

### Installer options

| Option | Description |
| --- | --- |
| `-InstallDir <path>` | Install location (default: `%LOCALAPPDATA%\KiloLauncher`) |
| `-NoDesktopShortcut` | Do not create the Desktop shortcut |
| `-SkipFlowRestart` | Do not restart Flow Launcher to reindex shortcuts |
| `-NoPrereqInstall` | Only check prerequisites; never prompt to install them |
| `-Uninstall` | Remove the shortcuts and installed files |
| `-Repo <owner/name>` | GitHub repo to download files from |
| `-Branch <name>` | Git branch to download files from (default: `main`) |

Options can also be passed to `KiloLauncherSetup.exe` and are forwarded to `install.ps1` (for example, `KiloLauncherSetup.exe -Uninstall`).

### Build the setup app

The setup app is written in Rust (`setup/`). To rebuild it:

```powershell
pwsh -File .\setup\build-setup.ps1
```

This requires Rust and the Windows SDK (`rc.exe`, used to embed the icon and version info), and copies `KiloLauncherSetup.exe` to the repository root.

## Usage

Open **Kilo Launcher** from the Start Menu, Desktop, or Flow Launcher (after reindexing), then start typing part of a folder name. Everything searches your whole drive, so results appear instantly.

| Key | Action |
| --- | --- |
| Type | Search for folders |
| `Up` / `Down` | Move selection |
| `Enter` | Launch Kilo in the selected folder |
| `Esc` / `Ctrl+C` | Cancel |
| `Backspace` | Delete last character |
| `Ctrl+U` | Clear the query |
| `Ctrl+V` | Paste the clipboard into the query |

You can also type or paste a full folder path (for example `"C:\Users\you\Projects\my-app"`) and press `Enter` to use it directly.

If Everything is not running, Kilo Launcher tries to start it. If Everything cannot be reached, it falls back to asking you for a folder path.

## Uninstall

From a clone or downloaded copy:

```powershell
pwsh -File .\install.ps1 -Uninstall
```

Or without downloading anything:

```powershell
pwsh -NoProfile -Command "& ([scriptblock]::Create((irm https://raw.githubusercontent.com/Necryl/KiloLauncher/main/install.ps1))) -Uninstall"
```

## Troubleshooting

- **`kilo` was not found on PATH** — install the Kilo CLI with `npm install -g @kilocode/cli`, make sure `%APPDATA%\npm` (or Bun's `~\.bun\bin`) is on your `PATH`, and run `kilo --version` to verify. On first run, use `/connect` inside Kilo to configure a provider.
- **Everything could not be reached** — make sure [Everything](https://www.voidtools.com/downloads/) is installed and running in the background. The launcher checks the standard install locations automatically.
- **PowerShell 7 is required** — install it with `winget install --id Microsoft.PowerShell --source winget` and run the installer with `pwsh`, not Windows PowerShell 5.1.
- **Shortcut does not appear in Flow Launcher** — run the installer again, or search for `Kilo Launcher` in Flow Launcher; you may need to restart Flow Launcher or rebuild its program index.

## Project files

| File | Purpose |
| --- | --- |
| `KiloLauncher.ps1` | The launcher itself: Everything search UI + starting `kilo` |
| `Everything.dll` | The Everything SDK DLL from [voidtools](https://www.voidtools.com/support/everything/sdk/) (x64), used for folder search |
| `icon.ico` | Kilo Launcher icon (Kilo logo with an `L` badge) used by the shortcuts |
| `install.ps1` | One-command installer / uninstaller |
| `KiloLauncherSetup.exe` | Double-click setup app; bundles `install.ps1` and offers to install PowerShell 7 if missing |
| `setup/` | Rust source and build script for `KiloLauncherSetup.exe` |
| `README.md` | This file |

## Credits and license

Kilo Launcher is released under the [MIT License](LICENSE).

`Everything.dll` is part of the [Everything SDK](https://www.voidtools.com/support/everything/sdk/) by [voidtools](https://www.voidtools.com/) and remains subject to its own terms. Everything itself must be installed and running.
