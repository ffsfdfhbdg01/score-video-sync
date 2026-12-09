<#
.SYNOPSIS
    Installs the Score Video Sync plugin for MuseScore Studio 4 on Windows.

.DESCRIPTION
    Copies the ScoreVideoSync plugin folder into MuseScore's plugins folder,
    finds mpv (optionally installs it with winget) and records its path for the
    plugin. Existing per-score settings are kept. No administrator rights are
    needed unless winget asks for them while installing mpv.

.PARAMETER PluginsDir
    Install into this folder instead of the one MuseScore is configured to use.

.PARAMETER InstallMpv
    Install mpv with winget without asking when it is missing.

.PARAMETER Uninstall
    Remove the plugin (and, with -Purge, its saved settings).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\install.ps1
.NOTES
    Copyright (C) 2026 Samuel Szulik (https://github.com/ffsfdfhbdg01)
    SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE and NOTICE)
#>
[CmdletBinding()]
param(
    [string]$PluginsDir,
    [switch]$InstallMpv,
    [switch]$Uninstall,
    [switch]$Purge
)

$ErrorActionPreference = 'Stop'
$PluginName = 'ScoreVideoSync'
$CodeFiles = @('ScoreVideoSync.qml', 'ScoreVideoSyncSettings.qml', 'score-video-sync.lua')

function Get-MuseScorePluginsDir {
    # MuseScore 4 keeps a custom plugins folder in its ini file.
    # (Settings > Preferences > Folders > Plugins), stored as paths\myPlugins.
    $ini = Join-Path $env:APPDATA 'MuseScore\MuseScore4.ini'
    if (Test-Path $ini) {
        $line = Select-String -Path $ini -Pattern '^(application\\)?paths\\myPlugins=(.+)$' | Select-Object -First 1
        if ($line) {
            $value = $line.Matches[0].Groups[2].Value.Trim().Trim('"')
            if ($value) { return $value }
        }
    }
    $docs = [Environment]::GetFolderPath('MyDocuments')
    return (Join-Path $docs 'MuseScore4\Plugins')
}

function Find-Mpv {
    $cmd = Get-Command mpv -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) {
        $path = $cmd.Source
        # mpv.com is a console wrapper around mpv.exe; launch the real player.
        if ($path -like '*.com') {
            $exe = [IO.Path]::ChangeExtension($path, '.exe')
            if (Test-Path $exe) { $path = $exe }
        }
        return $path
    }
    $candidates = @(
        "$env:ProgramFiles\mpv\mpv.exe",
        "$env:ProgramFiles\MPV Player\mpv.exe",
        "$env:LOCALAPPDATA\Programs\mpv\mpv.exe",
        "$env:USERPROFILE\scoop\apps\mpv\current\mpv.exe",
        "$env:ProgramData\chocolatey\lib\mpvio.install\tools\mpv.exe",
        "$env:ProgramData\chocolatey\bin\mpv.exe"
    )
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
    return $null
}

if (-not $PluginsDir) { $PluginsDir = Get-MuseScorePluginsDir }
$Target = Join-Path $PluginsDir $PluginName

if ($Uninstall) {
    if (-not (Test-Path $Target)) { Write-Host "Score Video Sync is not installed in $PluginsDir"; exit 0 }
    if ($Purge) {
        Remove-Item -Recurse -Force $Target
        Write-Host "Removed $Target (including settings)."
    } else {
        foreach ($f in $CodeFiles + @('mpv-path.txt')) {
            Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $Target $f)
        }
        Write-Host "Removed the plugin from $Target. Settings (svs-config.json) were kept; use -Purge to delete them."
    }
    exit 0
}

$Source = Join-Path $PSScriptRoot "plugin\$PluginName"
if (-not (Test-Path (Join-Path $Source 'ScoreVideoSync.qml'))) {
    throw "Plugin files not found next to this script ($Source). Run install.ps1 from the unpacked release folder."
}

Write-Host "Installing Score Video Sync into $Target"
New-Item -ItemType Directory -Force -Path $Target | Out-Null
foreach ($f in $CodeFiles) {
    Copy-Item -Force (Join-Path $Source $f) (Join-Path $Target $f)
}

$mpv = Find-Mpv
if (-not $mpv) {
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    $answer = 'n'
    if ($winget -and $InstallMpv) {
        $answer = 'y'
    } elseif ($winget -and [Environment]::UserInteractive) {
        $answer = Read-Host 'mpv was not found. Install it now with winget (shinchiro.mpv)? [y/N]'
    }
    if ($answer -match '^(y|t|yes|tak)$') {
        winget install --id shinchiro.mpv -e --source winget --accept-package-agreements --accept-source-agreements
        $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
        $mpv = Find-Mpv
    }
}

if ($mpv) {
    Set-Content -Path (Join-Path $Target 'mpv-path.txt') -Value ($mpv -replace '\\', '/') -Encoding ascii -NoNewline
    Write-Host "mpv: $mpv"
} else {
    Write-Warning 'mpv was not found. Install it (https://mpv.io/installation/ or "winget install shinchiro.mpv"), then run this installer again or set the path in Score Video Sync: Settings.'
}

Write-Host ''
Write-Host 'Done. Next steps:'
Write-Host '  1. Restart MuseScore Studio.'
Write-Host '  2. Home > Plugins: enable "Score Video Sync" and "Score Video Sync: Settings".'
Write-Host '  3. Save your score, open Plugins > Score Video Sync: Settings and choose the video.'
Write-Host '  4. Run Plugins > Score Video Sync.'
