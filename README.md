# Chrome Extension Viewer

A local PowerShell tool for reviewing Chrome extensions installed on this machine.

## Run The App

Open PowerShell in this folder and run:

```powershell
.\Start.ps1
```

The script scans the default Chrome extensions folder, starts a localhost server, and opens the browser UI. Keep the PowerShell window open while using the app. Press `Ctrl+C` in that window to stop it.

If PowerShell blocks scripts on your machine, run:

```powershell
powershell -ExecutionPolicy Bypass -File .\Start.ps1
```

## Options

```powershell
.\Start.ps1 -Port 8765
.\Start.ps1 -NoBrowser
.\Start.ps1 -ChromeExtensionsPath 'C:\Users\user\AppData\Local\Google\Chrome\User Data\Profile 1\Extensions'
```

`Start-ChromeExtensionViewer.ps1` still works, but `Start.ps1` is the recommended launcher.

## What The App Does

The browser UI is organized as a three-step review:

1. Scan the local Chrome extension profile.
2. Review all findings in plain language.
3. Select a finding to inspect the supporting evidence.

For each extension, the app shows:

- A natural-language risk finding
- Sensitive permissions and host access
- Popup, background, service worker, content script, and other entry points
- Local manifest and source paths
- Indexed source files
- Optional Chrome Web Store metadata

## Console Scanner

The console scanner remains available for quick terminal output:

```powershell
.\Get-ChromeExtensions.ps1
.\Get-ChromeExtensions.ps1 -AsJson
.\Get-ChromeExtensions.ps1 -IncludeStoreMetadata
.\Get-ChromeExtensions.ps1 -OpenInVSCode
.\Get-ChromeExtensions.ps1 -OpenWebStore
```

## Project Structure

- `Start.ps1`: recommended launcher
- `Start-ChromeExtensionViewer.ps1`: compatibility launcher
- `Get-ChromeExtensions.ps1`: console scanner wrapper
- `scripts\ChromeExtensionViewer.psm1`: inventory scan, manifest parsing, risk scoring, store metadata fetch, and localhost server
- `web\index.html`, `web\styles.css`, `web\app.js`: browser UI

## Notes

- The default scan path is `C:\Users\{User}\AppData\Local\Google\Chrome\User Data\Default\Extensions`.
- Friendly names are resolved from localized manifest tokens in `_locales` when possible.
- Chrome Web Store metadata is best-effort because the store page is not an official stable API.
- `Open in VS Code` requires the `code` command to be available on your `PATH`.
