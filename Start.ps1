#!/usr/bin/env powershell.exe
[CmdletBinding()]
param(
    [string]$ChromeProfilePath,
    [string]$ChromeExtensionsPath,
    [int]$Port = 8765,
    [switch]$NoBrowser,
    [switch]$Console,
    [switch]$IncludeStoreMetadata,
    [switch]$AsJson,
    [switch]$OpenInVSCode,
    [switch]$OpenWebStore
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$modulePath = Join-Path $scriptRoot 'src\ChromeExtensionViewer.psm1'

if (-not (Test-Path -Path $modulePath -PathType Leaf)) {
    throw "Viewer module not found: $modulePath"
}

Import-Module $modulePath -Force

$inventoryParameters = @{}

if ($PSBoundParameters.ContainsKey('ChromeProfilePath')) {
    $inventoryParameters.ChromeProfilePath = $ChromeProfilePath
}

if ($PSBoundParameters.ContainsKey('ChromeExtensionsPath')) {
    $inventoryParameters.ChromeExtensionsPath = $ChromeExtensionsPath
}

if ($Console -or $AsJson -or $OpenInVSCode -or $OpenWebStore) {
    $extensions = Get-ChromeExtensionInventory @inventoryParameters -IncludeStoreMetadata:$IncludeStoreMetadata

    if ($OpenInVSCode) {
        foreach ($extension in $extensions) {
            Open-ChromeExtensionResource -Action 'vscode' -Target $extension.FolderPath
        }
    }

if ($OpenWebStore) {
    foreach ($extension in $extensions) {
        if ($extension.WebStoreUrl -and ($extension.FromWebStore -eq $true -or $extension.Source -eq 'Chrome Web Store')) {
            Open-ChromeExtensionResource -Action 'store' -Target $extension.WebStoreUrl
        }
    }
}

    if ($AsJson) {
        $extensions | ConvertTo-Json -Depth 10
        return
    }

    $extensions |
        Sort-Object -Property Name |
        Select-Object Name, Id, Version, Source, Status, Author, Website, FolderPath |
        Format-Table -AutoSize
    return
}

Start-ChromeExtensionViewer @inventoryParameters -Port $Port -NoBrowser:$NoBrowser
