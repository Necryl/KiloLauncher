$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $PSScriptRoot 'Cargo.toml'

& cargo build --release --manifest-path $manifest
if ($LASTEXITCODE -ne 0) {
    throw "cargo build failed with exit code $LASTEXITCODE"
}

$built = Join-Path $PSScriptRoot 'target\release\KiloLauncherSetup.exe'
$output = Join-Path $root 'KiloLauncherSetup.exe'
Copy-Item -LiteralPath $built -Destination $output -Force
Write-Host "Built $output"
