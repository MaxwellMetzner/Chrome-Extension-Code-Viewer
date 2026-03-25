[CmdletBinding()]
param(
    [string]$ChromeExtensionsPath = (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data\Default\Extensions'),
    [switch]$IncludeStoreMetadata,
    [switch]$AsJson,
    [switch]$OpenInVSCode,
    [switch]$OpenWebStore
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'ChromeExtensionViewer.psm1') -Force

$extensions = Get-ChromeExtensionInventory -ChromeExtensionsPath $ChromeExtensionsPath -IncludeStoreMetadata:$IncludeStoreMetadata

if ($OpenInVSCode) {
    foreach ($extension in $extensions) {
        Open-ChromeExtensionResource -Action 'vscode' -Target $extension.FolderPath
    }
}

if ($OpenWebStore) {
    foreach ($extension in $extensions) {
        Open-ChromeExtensionResource -Action 'store' -Target $extension.WebStoreUrl
    }
}

if ($AsJson) {
    $extensions | ConvertTo-Json -Depth 8
    return
}

$extensions |
    Sort-Object -Property Name |
    Select-Object Name, Id, Version, @{ Name = 'Risk'; Expression = { $_.Risk.Level } }, FolderPath, WebStoreUrl |
    Format-Table -AutoSize