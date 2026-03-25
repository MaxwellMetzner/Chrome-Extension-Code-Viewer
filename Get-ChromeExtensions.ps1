#!/usr/bin/env powershell.exe
[CmdletBinding()]
param(
    [string]$ChromeExtensionsPath,
    [switch]$IncludeStoreMetadata,
    [switch]$AsJson,
    [switch]$OpenInVSCode,
    [switch]$OpenWebStore
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$targetScript = Join-Path $scriptRoot 'scripts\Get-ChromeExtensions.ps1'

if (-not (Test-Path -Path $targetScript -PathType Leaf)) {
    throw "Launcher target not found: $targetScript"
}

$parameters = @{
    IncludeStoreMetadata = $IncludeStoreMetadata
    AsJson = $AsJson
    OpenInVSCode = $OpenInVSCode
    OpenWebStore = $OpenWebStore
}

if ($PSBoundParameters.ContainsKey('ChromeExtensionsPath')) {
    $parameters.ChromeExtensionsPath = $ChromeExtensionsPath
}

& $targetScript @parameters