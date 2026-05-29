# Chrome Extension Viewer

A local PowerShell app for reviewing Chrome extensions installed in a Chrome profile, including Web Store installs, Chrome components, and unpacked/user-loaded extensions.

## Run The App

Open PowerShell in this folder and run:

```powershell
.\Start.ps1
```

The app scans the default Chrome profile, starts a localhost server, and opens the browser UI. Keep the PowerShell window open while using the app. Press `Ctrl+C` in that window to stop it.

If PowerShell blocks scripts on your machine, run:

```powershell
powershell -ExecutionPolicy Bypass -File .\Start.ps1
```

## Options

```powershell
.\Start.ps1 -Port 8765
.\Start.ps1 -NoBrowser
.\Start.ps1 -ChromeProfilePath 'C:\Users\user\AppData\Local\Google\Chrome\User Data\Profile 1'
.\Start.ps1 -ChromeExtensionsPath 'C:\Users\user\AppData\Local\Google\Chrome\User Data\Profile 1\Extensions'
```

For terminal output, use the same launcher:

```powershell
.\Start.ps1 -Console
.\Start.ps1 -Console -AsJson
.\Start.ps1 -Console -IncludeStoreMetadata
.\Start.ps1 -Console -OpenInVSCode
.\Start.ps1 -Console -OpenWebStore
```

## What The App Shows

The browser UI is a compact extension browser. The left side lists every detected extension, and selecting one opens the details on the right.

For each extension, the app shows:

- Name, ID, version, status, source, author, website, and store page when available
- Whether the extension came from the Chrome Web Store, a Chrome component path, or an unpacked/user-loaded folder
- Permissions colored by how powerful they are, from stronger red permissions to lower-power green permissions
- Declared, optional, active, granted, host, and content-script permissions
- Expandable sections for site access, popup, background, service worker, content script, DevTools, side panel, and other entry points
- Local manifest path, source folder, and an expandable indexed file tree

## Screenshots

### Permissions Overview

Permission cards are grouped by API permission name and color-coded by power level so higher-risk capabilities stand out quickly.

![Permissions overview](screenshots/permissions.jpg)

### Site Access Breakdown

Host patterns are listed with their effective power level and where each pattern was observed, including active, granted, and content-script access.

![Site access breakdown](screenshots/site_access.jpg)

### Entry Points

Extension entry points are grouped by type so you can inspect popup pages, service workers, background scripts, sandbox pages, and content scripts in one place.

![Entry points](screenshots/entry_points.jpg)

### Indexed Files

Indexed files are shown as an expandable tree with file names, extensions, and sizes to make packed extension contents easier to inspect.

![Indexed files](screenshots/indexed%20files.jpg)

## Project Structure

- `Start.ps1`: the only user-facing launcher
- `src\ChromeExtensionViewer.psm1`: inventory scan, profile parsing, permission classification, store link handling, and localhost server
- `web\index.html`, `web\styles.css`, `web\app.js`: browser UI

## Notes

- The default profile is `C:\Users\{User}\AppData\Local\Google\Chrome\User Data\Default`.
- Unpacked/user-loaded extensions are discovered from Chrome profile preference data, including `Preferences` and `Secure Preferences`.
- Friendly names are resolved from localized manifest tokens in `_locales` when possible.
- Chrome Web Store metadata is best-effort because the store page is not an official stable API.
- `Open in VS Code` requires the `code` command to be available on your `PATH`.
