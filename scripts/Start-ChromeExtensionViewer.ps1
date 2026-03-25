[CmdletBinding()]
param(
    [string]$ChromeExtensionsPath = (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data\Default\Extensions'),
    [int]$Port = 8765,
    [switch]$NoBrowser
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'ChromeExtensionViewer.psm1') -Force

Start-ChromeExtensionViewer -ChromeExtensionsPath $ChromeExtensionsPath -Port $Port -NoBrowser:$NoBrowser