[CmdletBinding()]
param(
    [string]$GodotPath,
    [switch]$Wsl,
    [switch]$Vr,
    [ValidateRange(1, 65535)]
    [int]$GatewayPort,
    [ValidateSet('Startup', 'Fixture', 'Wsl')]
    [string]$Check
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$candidate = $GodotPath
if (-not $candidate) { $candidate = $env:GODOT_EXE }
$localConfig = Join-Path $projectRoot 'config/tools.local.json'
if (-not $candidate -and (Test-Path -LiteralPath $localConfig)) {
    $candidate = (Get-Content -Raw -LiteralPath $localConfig | ConvertFrom-Json).godot
}
if (-not $candidate) {
    $command = Get-Command godot -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { $candidate = $command.Source }
}
if (-not $candidate -or -not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
    throw 'Pass -GodotPath, set GODOT_EXE, or set godot in config/tools.local.json to the Windows Godot console executable.'
}
$godot = (Resolve-Path -LiteralPath $candidate).ProviderPath

if ($Vr -and $Check) {
    throw '-Vr opens the headset game; run checks without it.'
}
if (($Wsl -and $Check -in @('Startup', 'Fixture')) -or ($GatewayPort -and $Check -eq 'Fixture')) {
    throw 'Choose the default desktop launcher, -Wsl, or -Check Startup, Fixture, or Wsl. The fixture suite selects its own ports.'
}
$useWsl = $Wsl -or $Check -eq 'Wsl'
# Desktop by default, like the school's -Desktop mode. -Vr starts OpenXR through the active runtime.
$engineArgs = @('--path', $projectRoot, '--xr-mode', $(if ($Vr) { 'on' } else { 'off' }))
$gameArgs = @()
if (-not $Vr) { $gameArgs += '--desktop' }
if ($useWsl) { $gameArgs += '--wsl' }
if ($GatewayPort) { $gameArgs += "--gateway=http://127.0.0.1:$GatewayPort" }

$oldToken = $env:OBS_ADMISSION_TOKEN
$oldGodotExe = $env:GODOT_EXE
$oldAppData = $env:APPDATA
$oldLocalAppData = $env:LOCALAPPDATA
$code = 1
Push-Location -LiteralPath $projectRoot
try {
    if ($Check) {
        $env:APPDATA = Join-Path $projectRoot '.local/AppData'
        $env:LOCALAPPDATA = Join-Path $projectRoot '.local/LocalAppData'
        New-Item -ItemType Directory -Force $env:APPDATA, $env:LOCALAPPDATA | Out-Null
        $expected = (Get-Content -Raw -LiteralPath (Join-Path $projectRoot 'config/tooling.json') | ConvertFrom-Json).godot_version
        $actual = (& $godot --version | Out-String).Trim()
        if ($LASTEXITCODE -ne 0 -or $actual -ne $expected) {
            throw "Godot version mismatch. Expected $expected, received '$actual'."
        }
    }

    $dotEnv = Join-Path $projectRoot '.env'
    if ($useWsl -and -not $env:OBS_ADMISSION_TOKEN -and (Test-Path -LiteralPath $dotEnv -PathType Leaf)) {
        foreach ($line in Get-Content -LiteralPath $dotEnv) {
            if ($line -match '^\s*(?:export\s+)?OBS_ADMISSION_TOKEN\s*=\s*(.*?)\s*$') {
                $env:OBS_ADMISSION_TOKEN = $Matches[1] -replace '^([''"])(.*)\1$', '$2'
            }
        }
    }
    if ($useWsl -and -not $env:OBS_ADMISSION_TOKEN) {
        $env:OBS_ADMISSION_TOKEN = Read-Host 'WSL development admission token' -MaskInput
        if (-not $env:OBS_ADMISSION_TOKEN) { throw 'A development admission token is required for WSL mode.' }
    } elseif (-not $useWsl) {
        $env:OBS_ADMISSION_TOKEN = $null
    }

    switch ($Check) {
        'Fixture' {
            $env:GODOT_EXE = $godot
            & node --test test/gateway.test.ts test/client.test.ts
            $code = $LASTEXITCODE
        }
        'Startup' {
            $engineArgs += @('--headless', '--quit-after', '3')
            $output = & $godot @engineArgs -- @gameArgs 2>&1
            $code = $LASTEXITCODE
            $output | Write-Output
            if ($output -match 'SCRIPT ERROR:|ERROR:|Parse Error') { $code = 1 }
        }
        'Wsl' {
            $engineArgs += @('--headless', '--script', 'res://test/wsl.gd')
            & $godot @engineArgs -- @gameArgs
            $code = $LASTEXITCODE
        }
        default {
            & $godot @engineArgs -- @gameArgs
            $code = $LASTEXITCODE
        }
    }
} finally {
    $env:OBS_ADMISSION_TOKEN = $oldToken
    $env:GODOT_EXE = $oldGodotExe
    $env:APPDATA = $oldAppData
    $env:LOCALAPPDATA = $oldLocalAppData
    Pop-Location
}
exit $code
