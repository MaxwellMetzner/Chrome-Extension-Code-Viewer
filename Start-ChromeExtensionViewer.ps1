#!/usr/bin/env powershell.exe
[CmdletBinding()]
param(
    [string]$ChromeExtensionsPath,
    [int]$Port = 8765,
    [switch]$NoBrowser
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$targetScript = Join-Path $scriptRoot 'scripts\Start-ChromeExtensionViewer.ps1'

if (-not (Test-Path -Path $targetScript -PathType Leaf)) {
    throw "Launcher target not found: $targetScript"
}

$parameters = @{
    Port = $Port
    NoBrowser = $NoBrowser
}

if ($PSBoundParameters.ContainsKey('ChromeExtensionsPath')) {
    $parameters.ChromeExtensionsPath = $ChromeExtensionsPath
}

& $targetScript @parameters