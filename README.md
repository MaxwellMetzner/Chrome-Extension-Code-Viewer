# Chrome Extension Viewer

This repo now contains a single local tool for exploring the Chrome extensions installed under:

- `C:\Users\{User}\AppData\Local\Google\Chrome\User Data\Default\Extensions`

The viewer combines four capabilities in one place:

- Local extension explorer
- Permission and risk dashboard
- Entry-point map for source files
- Chrome Web Store metadata enrichment

## Main Tool

- `Start-ChromeExtensionViewer.ps1`

Run it with:

```powershell
./Start-ChromeExtensionViewer.ps1
```

That starts a localhost server and opens the UI in your browser.

### Options

```powershell
./Start-ChromeExtensionViewer.ps1 -Port 8765
./Start-ChromeExtensionViewer.ps1 -NoBrowser
./Start-ChromeExtensionViewer.ps1 -ChromeExtensionsPath 'C:\Users\user\AppData\Local\Google\Chrome\User Data\Profile 1\Extensions'
```

## What The Viewer Shows

### Local explorer

- Extension name and ID
- Installed version and manifest version
- Source folder path and manifest path
- Search and filtering by text, risk, and manifest version
- Actions to open the source in VS Code, open the folder, or open the store page

### Permission and risk dashboard

- Requested permissions
- Host permissions
- Optional permissions
- Content script match patterns
- High-risk permissions like `debugger`, `proxy`, `tabs`, and `webRequest`
- A simple risk score and level based on broad host access and sensitive capabilities

### Entry-point map

- Popup
- Options page
- Service worker or background page
- Background scripts
- Content scripts and their JS and CSS files
- DevTools page
- Side panel
- Chrome URL overrides
- Sandbox pages
- Web-accessible resources

### Store metadata enrichment

Loaded on demand per extension:

- Store title
- Developer
- User count
- Rating and ratings count
- Category
- Store version
- Updated date
- Website, support, and privacy links when they can be extracted

## Console Scanner

The original script still exists as a thin wrapper over the shared module:

- `Get-ChromeExtensions.ps1`

Examples:

```powershell
./Get-ChromeExtensions.ps1
./Get-ChromeExtensions.ps1 -AsJson
./Get-ChromeExtensions.ps1 -IncludeStoreMetadata
./Get-ChromeExtensions.ps1 -OpenInVSCode
./Get-ChromeExtensions.ps1 -OpenWebStore
```

## Internal Structure

- `scripts\ChromeExtensionViewer.psm1`: inventory scan, manifest parsing, risk scoring, store metadata fetch, and localhost server
- `scripts\Start-ChromeExtensionViewer.ps1`: launches the viewer
- `scripts\Get-ChromeExtensions.ps1`: console wrapper
- `web\index.html`, `web\styles.css`, `web\app.js`: browser UI

## Notes

- Friendly names are resolved from localized manifest tokens in `_locales` when needed.
- Store metadata is best-effort because Chrome Web Store pages are not an official stable API.
- `Open in VS Code` requires the `code` command to be available on your `PATH`.
- The root-level `.ps1` wrappers include a shebang so `./Start-ChromeExtensionViewer.ps1` and `./Get-ChromeExtensions.ps1` also work from Git Bash when `powershell.exe` is on `PATH`.
