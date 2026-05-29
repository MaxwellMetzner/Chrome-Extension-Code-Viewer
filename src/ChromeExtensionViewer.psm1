Set-StrictMode -Version Latest
Add-Type -AssemblyName System.Net.Http

$script:PermissionRiskCatalog = @{
    debugger = @{ Level = 'Critical'; Score = 5; Description = 'Can attach to tabs and inspect or modify browser activity.' }
    nativeMessaging = @{ Level = 'Critical'; Score = 5; Description = 'Can exchange messages with native apps installed on this computer.' }
    proxy = @{ Level = 'Critical'; Score = 5; Description = 'Can route browser traffic through a configured proxy.' }
    webRequestBlocking = @{ Level = 'Critical'; Score = 5; Description = 'Can observe and block or modify network requests.' }
    declarativeNetRequestWithHostAccess = @{ Level = 'High'; Score = 4; Description = 'Can change network behavior on sites the extension can access.' }
    desktopCapture = @{ Level = 'High'; Score = 4; Description = 'Can capture the screen, windows, or tabs after user approval.' }
    downloads = @{ Level = 'High'; Score = 4; Description = 'Can download files and read or change download history.' }
    history = @{ Level = 'High'; Score = 4; Description = 'Can read and change browsing history.' }
    management = @{ Level = 'High'; Score = 4; Description = 'Can inspect or manage other installed extensions and apps.' }
    scripting = @{ Level = 'High'; Score = 4; Description = 'Can inject scripts into pages covered by host access.' }
    tabs = @{ Level = 'High'; Score = 4; Description = 'Can access sensitive tab details such as URLs and titles.' }
    webNavigation = @{ Level = 'High'; Score = 4; Description = 'Can observe browser navigation events.' }
    webRequest = @{ Level = 'High'; Score = 4; Description = 'Can observe network requests made by the browser.' }
    browsingData = @{ Level = 'High'; Score = 4; Description = 'Can remove browsing data such as cache, history, or cookies.' }
    cookies = @{ Level = 'High'; Score = 4; Description = 'Can read and change cookies for sites it can access.' }
    privacy = @{ Level = 'High'; Score = 4; Description = 'Can change privacy-related browser settings.' }
    activeTab = @{ Level = 'Medium'; Score = 3; Description = 'Can temporarily access the active tab after user interaction.' }
    bookmarks = @{ Level = 'Medium'; Score = 3; Description = 'Can read and change bookmarks.' }
    clipboardRead = @{ Level = 'Medium'; Score = 3; Description = 'Can read from the clipboard.' }
    clipboardWrite = @{ Level = 'Medium'; Score = 3; Description = 'Can write to the clipboard.' }
    declarativeNetRequest = @{ Level = 'Medium'; Score = 3; Description = 'Can apply declarative network request rules.' }
    geolocation = @{ Level = 'Medium'; Score = 3; Description = 'Can request location access.' }
    identity = @{ Level = 'Medium'; Score = 3; Description = 'Can use Chrome identity APIs for sign-in flows.' }
    'identity.email' = @{ Level = 'Medium'; Score = 3; Description = 'Can access the signed-in account email address.' }
    topSites = @{ Level = 'Medium'; Score = 3; Description = 'Can read the browser top sites list.' }
    storage = @{ Level = 'Low'; Score = 1; Description = 'Can store extension data locally or sync it through Chrome.' }
    alarms = @{ Level = 'Low'; Score = 1; Description = 'Can schedule extension tasks.' }
    contextMenus = @{ Level = 'Low'; Score = 1; Description = 'Can add items to browser context menus.' }
    notifications = @{ Level = 'Low'; Score = 1; Description = 'Can show notifications.' }
    offscreen = @{ Level = 'Low'; Score = 1; Description = 'Can run an offscreen document for extension work.' }
    sidePanel = @{ Level = 'Low'; Score = 1; Description = 'Can show content in Chrome side panel.' }
    unlimitedStorage = @{ Level = 'Low'; Score = 1; Description = 'Can store more extension data than normal quota limits.' }
}

$script:HighRiskPermissions = @(
    $script:PermissionRiskCatalog.Keys |
        Where-Object { $script:PermissionRiskCatalog[$_]['Score'] -ge 4 } |
        Sort-Object
)

function Get-VersionSortKey {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Version
    )

    $segments = [regex]::Matches($Version, '\d+') | ForEach-Object {
        $_.Value.PadLeft(10, '0')
    }

    if (-not $segments) {
        return $Version
    }

    return ($segments -join '.')
}

function Get-LatestVersionFolder {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExtensionRoot
    )

    $versionFolders = Get-ChildItem -Path $ExtensionRoot -Directory -ErrorAction SilentlyContinue |
        Sort-Object -Property @{ Expression = { Get-VersionSortKey -Version $_.Name }; Descending = $true }

    return $versionFolders | Select-Object -First 1
}

function Get-ManifestPropertyValue {
    param(
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [psobject]$Manifest,

        [Parameter(Mandatory = $true)]
        [string]$PropertyName
    )

    if ($null -eq $Manifest) {
        return $null
    }

    $property = $Manifest.PSObject.Properties[$PropertyName]

    if ($null -eq $property) {
        return $null
    }

    return $property.Value
}

function Get-ManifestData {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ManifestPath
    )

    return Get-Content -Path $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Resolve-LocalizedMessage {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$MessageToken,

        [Parameter(Mandatory = $true)]
        [string]$ExtensionVersionPath,

        [string]$DefaultLocale
    )

    if ([string]::IsNullOrWhiteSpace($MessageToken)) {
        return $MessageToken
    }

    if ($MessageToken -notmatch '^__MSG_(.+)__$') {
        return $MessageToken
    }

    $messageKey = $Matches[1]
    $localesRoot = Join-Path $ExtensionVersionPath '_locales'

    if (-not (Test-Path -Path $localesRoot -PathType Container)) {
        return $MessageToken
    }

    $candidateLocales = New-Object System.Collections.Generic.List[string]

    if ($DefaultLocale) {
        [void]$candidateLocales.Add($DefaultLocale)
    }

    foreach ($fallbackLocale in @('en', 'en_US', 'en_GB')) {
        [void]$candidateLocales.Add($fallbackLocale)
    }

    foreach ($localeFolder in (Get-ChildItem -Path $localesRoot -Directory -ErrorAction SilentlyContinue)) {
        [void]$candidateLocales.Add($localeFolder.Name)
    }

    foreach ($locale in ($candidateLocales | Select-Object -Unique)) {
        $messagesPath = Join-Path (Join-Path $localesRoot $locale) 'messages.json'

        if (-not (Test-Path -Path $messagesPath -PathType Leaf)) {
            continue
        }

        try {
            $messages = Get-Content -Path $messagesPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $entry = $messages.$messageKey
            if ($null -ne $entry -and $entry.message) {
                return [string]$entry.message
            }
        }
        catch {
            continue
        }
    }

    return $MessageToken
}

function ConvertTo-StringArray {
    param(
        $Value
    )

    $result = New-Object System.Collections.Generic.List[string]

    if ($null -eq $Value) {
        return @()
    }

    if ($Value -is [psobject] -and -not ($Value -is [string]) -and (($Value.PSObject.Properties | Measure-Object).Count -gt 0)) {
        return @()
    }

    if ($Value -is [string]) {
        if (-not [string]::IsNullOrWhiteSpace($Value)) {
            [void]$result.Add($Value)
        }
        return $result.ToArray()
    }

    foreach ($item in $Value) {
        if ($null -eq $item) {
            continue
        }

        if ($item -is [psobject] -and (($item.PSObject.Properties | Measure-Object).Count -gt 0)) {
            continue
        }

        $stringValue = [string]$item
        if (-not [string]::IsNullOrWhiteSpace($stringValue)) {
            [void]$result.Add($stringValue)
        }
    }

    return $result.ToArray()
}

function Resolve-ChromeScanPaths {
    param(
        [string]$ChromeProfilePath,
        [string]$ChromeExtensionsPath
    )

    if ([string]::IsNullOrWhiteSpace($ChromeProfilePath)) {
        if (-not [string]::IsNullOrWhiteSpace($ChromeExtensionsPath) -and (Split-Path -Path $ChromeExtensionsPath -Leaf) -ieq 'Extensions') {
            $ChromeProfilePath = Split-Path -Path $ChromeExtensionsPath -Parent
        }
        else {
            $ChromeProfilePath = Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data\Default'
        }
    }

    if ([string]::IsNullOrWhiteSpace($ChromeExtensionsPath)) {
        $ChromeExtensionsPath = Join-Path $ChromeProfilePath 'Extensions'
    }

    return [PSCustomObject]@{
        ChromeProfilePath = $ChromeProfilePath
        ChromeExtensionsPath = $ChromeExtensionsPath
        PreferencesPath = Join-Path $ChromeProfilePath 'Preferences'
        SecurePreferencesPath = Join-Path $ChromeProfilePath 'Secure Preferences'
    }
}

function Get-ChromeProfilePreferences {
    param(
        [string]$ChromeProfilePath,
        [string]$FileName = 'Preferences'
    )

    if ([string]::IsNullOrWhiteSpace($ChromeProfilePath)) {
        return $null
    }

    $preferencesPath = Join-Path $ChromeProfilePath $FileName
    if (-not (Test-Path -Path $preferencesPath -PathType Leaf)) {
        return $null
    }

    try {
        return Get-Content -Path $preferencesPath -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    catch {
        Write-Warning "Could not read Chrome profile Preferences: $($_.Exception.Message)"
        return $null
    }
}

function Get-ProfileExtensionSettingsMap {
    param(
        [string]$ChromeProfilePath
    )

    $settingsMap = @{}
    foreach ($preferenceFileName in @('Preferences', 'Secure Preferences')) {
        $preferences = Get-ChromeProfilePreferences -ChromeProfilePath $ChromeProfilePath -FileName $preferenceFileName
        $extensionsNode = Get-ManifestPropertyValue -Manifest $preferences -PropertyName 'extensions'
        $settingsNode = Get-ManifestPropertyValue -Manifest $extensionsNode -PropertyName 'settings'

        if ($null -eq $settingsNode) {
            continue
        }

        foreach ($property in $settingsNode.PSObject.Properties) {
            $settingsMap[$property.Name] = $property.Value
        }
    }

    return $settingsMap
}

function Resolve-PreferenceExtensionPath {
    param(
        [psobject]$Settings,
        [string]$ChromeProfilePath,
        [string]$ChromeExtensionsPath
    )

    $pathValue = [string](Get-ManifestPropertyValue -Manifest $Settings -PropertyName 'path')
    if ([string]::IsNullOrWhiteSpace($pathValue)) {
        return $null
    }

    $candidates = New-Object System.Collections.Generic.List[string]
    if ([System.IO.Path]::IsPathRooted($pathValue)) {
        [void]$candidates.Add($pathValue)
    }
    else {
        if (-not [string]::IsNullOrWhiteSpace($ChromeProfilePath)) {
            [void]$candidates.Add((Join-Path $ChromeProfilePath $pathValue))
        }

        if (-not [string]::IsNullOrWhiteSpace($ChromeExtensionsPath)) {
            [void]$candidates.Add((Join-Path $ChromeExtensionsPath $pathValue))
        }
    }

    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        if (Test-Path -Path $candidate -PathType Container) {
            return (Resolve-Path -Path $candidate).Path
        }
    }

    return ($candidates | Select-Object -First 1)
}

function Test-PathInside {
    param(
        [string]$Path,
        [string]$ParentPath
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or [string]::IsNullOrWhiteSpace($ParentPath)) {
        return $false
    }

    try {
        $trimChars = [char[]]@('\', '/')
        $resolvedPath = [System.IO.Path]::GetFullPath($Path).TrimEnd($trimChars)
        $resolvedParentPath = [System.IO.Path]::GetFullPath($ParentPath).TrimEnd($trimChars)
        $comparison = [System.StringComparison]::OrdinalIgnoreCase

        return $resolvedPath.Equals($resolvedParentPath, $comparison) -or
            $resolvedPath.StartsWith("$resolvedParentPath$([System.IO.Path]::DirectorySeparatorChar)", $comparison)
    }
    catch {
        return $false
    }
}

function ConvertTo-NullableBoolean {
    param(
        $Value
    )

    if ($null -eq $Value) {
        return $null
    }

    if ($Value -is [bool]) {
        return $Value
    }

    $stringValue = [string]$Value
    if ($stringValue -match '^(true|1)$') {
        return $true
    }

    if ($stringValue -match '^(false|0)$') {
        return $false
    }

    return $null
}

function ConvertTo-DisplayText {
    param(
        $Value
    )

    if ($null -eq $Value) {
        return $null
    }

    if ($Value -is [string]) {
        if ([string]::IsNullOrWhiteSpace($Value)) {
            return $null
        }

        return $Value
    }

    if ($Value -is [array]) {
        return ((ConvertTo-StringArray -Value $Value) -join ', ')
    }

    $properties = @($Value.PSObject.Properties)
    if ($properties.Count -gt 0) {
        $preferredValues = foreach ($propertyName in @('name', 'email', 'url')) {
            $property = $Value.PSObject.Properties[$propertyName]
            if ($null -ne $property -and -not [string]::IsNullOrWhiteSpace([string]$property.Value)) {
                [string]$property.Value
            }
        }

        if ($preferredValues) {
            return ($preferredValues -join ', ')
        }

        return (($properties | ForEach-Object { "$($_.Name): $($_.Value)" }) -join '; ')
    }

    return [string]$Value
}

function Get-ExtensionStatus {
    param(
        [psobject]$Settings
    )

    $activeBit = ConvertTo-NullableBoolean -Value (Get-ManifestPropertyValue -Manifest $Settings -PropertyName 'active_bit')
    if ($null -ne $activeBit) {
        if ($activeBit) {
            return 'Enabled'
        }

        return 'Disabled'
    }

    $state = Get-ManifestPropertyValue -Manifest $Settings -PropertyName 'state'
    if ($null -eq $state) {
        $disableReasons = Get-ManifestPropertyValue -Manifest $Settings -PropertyName 'disable_reasons'
        if ($null -ne $disableReasons) {
            try {
                if ([int]$disableReasons -ne 0) {
                    return 'Disabled'
                }
            }
            catch {
            }
        }

        if ($null -ne $Settings) {
            return 'Enabled'
        }

        return 'Detected'
    }

    try {
        if ([int]$state -eq 1) {
            return 'Enabled'
        }

        if ([int]$state -eq 0) {
            return 'Disabled'
        }

        return "State $state"
    }
    catch {
        return "State $state"
    }
}

function Get-ExtensionSourceInfo {
    param(
        [psobject]$Settings,
        [string]$SourcePath,
        [string]$ChromeExtensionsPath
    )

    $fromWebStore = ConvertTo-NullableBoolean -Value (Get-ManifestPropertyValue -Manifest $Settings -PropertyName 'from_webstore')
    $location = Get-ManifestPropertyValue -Manifest $Settings -PropertyName 'location'
    $locationNumber = $null
    if ($null -ne $location) {
        try {
            $locationNumber = [int]$location
        }
        catch {
            $locationNumber = $null
        }
    }

    $isOutsideProfileExtensions = -not [string]::IsNullOrWhiteSpace($SourcePath) -and
        -not (Test-PathInside -Path $SourcePath -ParentPath $ChromeExtensionsPath)
    $isUnpacked = ($locationNumber -eq 4) -or ($isOutsideProfileExtensions -and $null -eq $locationNumber -and $fromWebStore -ne $true)

    $source = if ($isUnpacked) {
        'Unpacked / user loaded'
    }
    elseif ($locationNumber -eq 5) {
        'Chrome component'
    }
    elseif ($fromWebStore -eq $true) {
        'Chrome Web Store'
    }
    elseif ($fromWebStore -eq $false) {
        'Local, external, or policy-installed'
    }
    elseif ($null -ne $Settings) {
        'Chrome profile'
    }
    else {
        'Extension folder'
    }

    return [PSCustomObject]@{
        Source = $source
        IsUnpacked = $isUnpacked
        FromWebStore = $fromWebStore
        InstallLocation = if ($null -ne $location) { [string]$location } else { $null }
    }
}

function Get-HostPatternRisk {
    param(
        [string]$Pattern
    )

    if ([string]::IsNullOrWhiteSpace($Pattern)) {
        return $null
    }

    if ($Pattern -match '<all_urls>|^\*://\*/\*|^https?://\*/\*') {
        return @{ Level = 'Critical'; Score = 5; Description = 'Can access every or nearly every website.' }
    }

    if ($Pattern -match '^\*://') {
        return @{ Level = 'High'; Score = 4; Description = 'Can access this host across any scheme.' }
    }

    if ($Pattern -match '\*') {
        return @{ Level = 'Medium'; Score = 3; Description = 'Can access a wildcard set of matching pages.' }
    }

    return @{ Level = 'Low'; Score = 1; Description = 'Limited to a specific host pattern.' }
}

function New-PermissionRiskItem {
    param(
        [string]$Name,
        [string]$Type,
        [string]$Source,
        [bool]$Optional = $false,
        [bool]$Active = $false
    )

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $null
    }

    $definition = if ($Type -match 'Host|Content script') {
        Get-HostPatternRisk -Pattern $Name
    }
    elseif ($script:PermissionRiskCatalog.ContainsKey($Name)) {
        $script:PermissionRiskCatalog[$Name]
    }
    else {
        @{ Level = 'Low'; Score = 1; Description = 'No elevated browser capability was found for this permission name.' }
    }

    return [PSCustomObject]@{
        Name = $Name
        Type = $Type
        Source = $Source
        Level = $definition['Level']
        Score = $definition['Score']
        Description = $definition['Description']
        Optional = $Optional
        Active = $Active
    }
}

function Add-PermissionRiskItems {
    param(
        [System.Collections.Generic.List[object]]$Items,
        [string[]]$Names,
        [string]$Type,
        [string]$Source,
        [bool]$Optional = $false,
        [bool]$Active = $false
    )

    foreach ($name in (ConvertTo-StringArray -Value $Names | Select-Object -Unique)) {
        $item = New-PermissionRiskItem -Name $name -Type $Type -Source $Source -Optional:$Optional -Active:$Active
        if ($null -ne $item) {
            [void]$Items.Add($item)
        }
    }
}

function Test-RelativeExtensionPath {
    param(
        [string]$PathValue
    )

    if ([string]::IsNullOrWhiteSpace($PathValue)) {
        return $false
    }

    return -not ([Uri]::IsWellFormedUriString($PathValue, [UriKind]::Absolute))
}

function Resolve-ExtensionFileCandidates {
    param(
        [string[]]$RelativePaths,
        [string]$BasePath
    )

    $files = New-Object System.Collections.Generic.List[object]

    foreach ($relativePath in ($RelativePaths | Select-Object -Unique)) {
        if (-not (Test-RelativeExtensionPath -PathValue $relativePath)) {
            continue
        }

        $candidatePath = if ([string]::IsNullOrWhiteSpace($BasePath)) { $null } else { Join-Path $BasePath $relativePath }
        $exists = if ($candidatePath) { Test-Path -Path $candidatePath -PathType Leaf } else { $false }

        $files.Add([PSCustomObject]@{
            RelativePath = $relativePath
            FullPath = $candidatePath
            Exists = $exists
        }) | Out-Null
    }

    return $files.ToArray()
}

function Get-ContentScriptEntries {
    param(
        [psobject]$Manifest,
        [string]$BasePath
    )

    $contentScriptEntries = New-Object System.Collections.Generic.List[object]
    $contentScripts = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'content_scripts'

    if ($null -eq $contentScripts) {
        return @()
    }

    foreach ($contentScript in $contentScripts) {
        $matches = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $contentScript -PropertyName 'matches')
        $jsFiles = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $contentScript -PropertyName 'js')
        $cssFiles = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $contentScript -PropertyName 'css')

        $contentScriptEntries.Add([PSCustomObject]@{
            Matches = $matches
            Js = Resolve-ExtensionFileCandidates -RelativePaths $jsFiles -BasePath $BasePath
            Css = Resolve-ExtensionFileCandidates -RelativePaths $cssFiles -BasePath $BasePath
            RunAt = [string](Get-ManifestPropertyValue -Manifest $contentScript -PropertyName 'run_at')
            AllFrames = [bool](Get-ManifestPropertyValue -Manifest $contentScript -PropertyName 'all_frames')
            MatchAboutBlank = [bool](Get-ManifestPropertyValue -Manifest $contentScript -PropertyName 'match_about_blank')
        }) | Out-Null
    }

    return $contentScriptEntries.ToArray()
}

function Get-EntryPointMap {
    param(
        [psobject]$Manifest,
        [string]$BasePath
    )

    $background = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'background'
    $action = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'action'
    $browserAction = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'browser_action'
    $pageAction = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'page_action'
    $optionsPage = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'options_page'
    $optionsUi = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'options_ui'
    $devtoolsPage = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'devtools_page'
    $sidePanel = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'side_panel'
    $sandbox = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'sandbox'
    $chromeUrlOverrides = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'chrome_url_overrides'
    $webAccessibleResources = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'web_accessible_resources'

    $popupPath = $null
    foreach ($candidate in @($action, $browserAction, $pageAction)) {
        if ($null -eq $candidate) {
            continue
        }

        $defaultPopup = Get-ManifestPropertyValue -Manifest $candidate -PropertyName 'default_popup'
        if ($defaultPopup) {
            $popupPath = [string]$defaultPopup
            break
        }
    }

    $backgroundScripts = @()
    $serviceWorker = $null
    $backgroundPage = $null
    $persistent = $false

    if ($null -ne $background) {
        $backgroundScripts = Resolve-ExtensionFileCandidates -RelativePaths (ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $background -PropertyName 'scripts')) -BasePath $BasePath
        $serviceWorkerValue = Get-ManifestPropertyValue -Manifest $background -PropertyName 'service_worker'
        if ($serviceWorkerValue) {
            $serviceWorker = (Resolve-ExtensionFileCandidates -RelativePaths @([string]$serviceWorkerValue) -BasePath $BasePath | Select-Object -First 1)
        }

        $backgroundPageValue = Get-ManifestPropertyValue -Manifest $background -PropertyName 'page'
        if ($backgroundPageValue) {
            $backgroundPage = (Resolve-ExtensionFileCandidates -RelativePaths @([string]$backgroundPageValue) -BasePath $BasePath | Select-Object -First 1)
        }

        $persistent = [bool](Get-ManifestPropertyValue -Manifest $background -PropertyName 'persistent')
    }

    $optionsPageCandidate = $null
    if ($optionsPage) {
        $optionsPageCandidate = (Resolve-ExtensionFileCandidates -RelativePaths @([string]$optionsPage) -BasePath $BasePath | Select-Object -First 1)
    }
    elseif ($null -ne $optionsUi) {
        $optionsUiPage = Get-ManifestPropertyValue -Manifest $optionsUi -PropertyName 'page'
        if ($optionsUiPage) {
            $optionsPageCandidate = (Resolve-ExtensionFileCandidates -RelativePaths @([string]$optionsUiPage) -BasePath $BasePath | Select-Object -First 1)
        }
    }

    $sidePanelPath = $null
    if ($null -ne $sidePanel) {
        $defaultSidePanel = Get-ManifestPropertyValue -Manifest $sidePanel -PropertyName 'default_path'
        if ($defaultSidePanel) {
            $sidePanelPath = (Resolve-ExtensionFileCandidates -RelativePaths @([string]$defaultSidePanel) -BasePath $BasePath | Select-Object -First 1)
        }
    }

    $sandboxPages = @()
    if ($null -ne $sandbox) {
        $sandboxPages = Resolve-ExtensionFileCandidates -RelativePaths (ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $sandbox -PropertyName 'pages')) -BasePath $BasePath
    }

    $overrides = @()
    if ($null -ne $chromeUrlOverrides) {
        foreach ($property in $chromeUrlOverrides.PSObject.Properties) {
            if ($property.Value) {
                $overrides += [PSCustomObject]@{
                    Page = $property.Name
                    Resource = (Resolve-ExtensionFileCandidates -RelativePaths @([string]$property.Value) -BasePath $BasePath | Select-Object -First 1)
                }
            }
        }
    }

    $webResources = New-Object System.Collections.Generic.List[object]
    if ($webAccessibleResources -is [string]) {
        $webResources.Add([PSCustomObject]@{
            Resources = Resolve-ExtensionFileCandidates -RelativePaths @($webAccessibleResources) -BasePath $BasePath
            Matches = @()
        }) | Out-Null
    }
    elseif ($webAccessibleResources) {
        foreach ($resourceBlock in $webAccessibleResources) {
            if ($resourceBlock.PSObject.Properties.Name -contains 'resources') {
                $webResources.Add([PSCustomObject]@{
                    Resources = Resolve-ExtensionFileCandidates -RelativePaths (ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $resourceBlock -PropertyName 'resources')) -BasePath $BasePath
                    Matches = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $resourceBlock -PropertyName 'matches')
                }) | Out-Null
            }
            else {
                foreach ($resourceEntry in (ConvertTo-StringArray -Value $resourceBlock)) {
                    $webResources.Add([PSCustomObject]@{
                        Resources = Resolve-ExtensionFileCandidates -RelativePaths @($resourceEntry) -BasePath $BasePath
                        Matches = @()
                    }) | Out-Null
                }
            }
        }
    }

    return [PSCustomObject]@{
        Popup = if ($popupPath) { Resolve-ExtensionFileCandidates -RelativePaths @($popupPath) -BasePath $BasePath | Select-Object -First 1 } else { $null }
        OptionsPage = $optionsPageCandidate
        ServiceWorker = $serviceWorker
        BackgroundPage = $backgroundPage
        BackgroundScripts = $backgroundScripts
        BackgroundPersistent = $persistent
        DevToolsPage = if ($devtoolsPage) { Resolve-ExtensionFileCandidates -RelativePaths @([string]$devtoolsPage) -BasePath $BasePath | Select-Object -First 1 } else { $null }
        SidePanel = $sidePanelPath
        ChromeUrlOverrides = $overrides
        SandboxPages = $sandboxPages
        ContentScripts = Get-ContentScriptEntries -Manifest $Manifest -BasePath $BasePath
        WebAccessibleResources = $webResources.ToArray()
    }
}

function Get-PermissionSummary {
    param(
        [psobject]$Manifest,
        [string]$BasePath,
        [psobject]$ProfileSettings
    )

    $permissions = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'permissions')
    $hostPermissions = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'host_permissions')
    $optionalPermissions = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'optional_permissions')
    $optionalHostPermissions = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'optional_host_permissions')
    $externallyConnectable = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'externally_connectable'
    $activePermissions = Get-ManifestPropertyValue -Manifest $ProfileSettings -PropertyName 'active_permissions'
    $grantedPermissions = Get-ManifestPropertyValue -Manifest $ProfileSettings -PropertyName 'granted_permissions'
    $activeApiPermissions = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $activePermissions -PropertyName 'api')
    $activeExplicitHosts = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $activePermissions -PropertyName 'explicit_host')
    $activeScriptableHosts = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $activePermissions -PropertyName 'scriptable_host')
    $grantedApiPermissions = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $grantedPermissions -PropertyName 'api')
    $grantedExplicitHosts = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $grantedPermissions -PropertyName 'explicit_host')
    $grantedScriptableHosts = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $grantedPermissions -PropertyName 'scriptable_host')

    $contentMatches = New-Object System.Collections.Generic.List[string]
    foreach ($contentScript in (Get-ContentScriptEntries -Manifest $Manifest -BasePath $BasePath)) {
        foreach ($pattern in $contentScript.Matches) {
            [void]$contentMatches.Add($pattern)
        }
    }

    $allHostPatterns = @(
        $hostPermissions +
        $optionalHostPermissions +
        ($contentMatches.ToArray()) +
        $activeExplicitHosts +
        $activeScriptableHosts +
        $grantedExplicitHosts +
        $grantedScriptableHosts
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique
    $allApiPermissions = @($permissions + $optionalPermissions + $activeApiPermissions + $grantedApiPermissions) |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        Select-Object -Unique
    $highRiskPermissions = $allApiPermissions |
        Where-Object { $script:PermissionRiskCatalog.ContainsKey($_) -and $script:PermissionRiskCatalog[$_]['Score'] -ge 4 } |
        Select-Object -Unique
    $allUrlsAccess = $allHostPatterns | Where-Object { $_ -match '<all_urls>|https?://\*/\*|\*://\*/\*' }
    $permissionRiskItems = New-Object System.Collections.Generic.List[object]

    Add-PermissionRiskItems -Items $permissionRiskItems -Names $permissions -Type 'Permission' -Source 'Required manifest permission'
    Add-PermissionRiskItems -Items $permissionRiskItems -Names $optionalPermissions -Type 'Permission' -Source 'Optional manifest permission' -Optional:$true
    Add-PermissionRiskItems -Items $permissionRiskItems -Names $hostPermissions -Type 'Host permission' -Source 'Required host access'
    Add-PermissionRiskItems -Items $permissionRiskItems -Names $optionalHostPermissions -Type 'Host permission' -Source 'Optional host access' -Optional:$true
    Add-PermissionRiskItems -Items $permissionRiskItems -Names ($contentMatches.ToArray()) -Type 'Content script match' -Source 'Content script access'
    Add-PermissionRiskItems -Items $permissionRiskItems -Names $activeApiPermissions -Type 'Active permission' -Source 'Active in Chrome profile' -Active:$true
    Add-PermissionRiskItems -Items $permissionRiskItems -Names $activeExplicitHosts -Type 'Active host permission' -Source 'Active explicit host access' -Active:$true
    Add-PermissionRiskItems -Items $permissionRiskItems -Names $activeScriptableHosts -Type 'Active host permission' -Source 'Active scriptable host access' -Active:$true

    $riskItemsByKey = @{}
    foreach ($item in $permissionRiskItems.ToArray()) {
        $key = "$($item.Name)|$($item.Type)|$($item.Source)"
        if (-not $riskItemsByKey.ContainsKey($key)) {
            $riskItemsByKey[$key] = $item
        }
    }

    return [PSCustomObject]@{
        Permissions = $permissions
        HostPermissions = $hostPermissions
        OptionalPermissions = $optionalPermissions
        OptionalHostPermissions = $optionalHostPermissions
        ActiveApiPermissions = $activeApiPermissions
        ActiveExplicitHosts = $activeExplicitHosts
        ActiveScriptableHosts = $activeScriptableHosts
        GrantedApiPermissions = $grantedApiPermissions
        GrantedExplicitHosts = $grantedExplicitHosts
        GrantedScriptableHosts = $grantedScriptableHosts
        ContentScriptMatches = $contentMatches.ToArray() | Select-Object -Unique
        HighRiskPermissions = $highRiskPermissions
        HasAllUrlsAccess = (($allUrlsAccess | Measure-Object).Count -gt 0)
        PermissionRiskItems = $riskItemsByKey.Values |
            Sort-Object -Property @{ Expression = { [int]$_.Score }; Descending = $true }, @{ Expression = { $_.Name }; Ascending = $true }, @{ Expression = { $_.Source }; Ascending = $true }
        ExternallyConnectableMatches = if ($externallyConnectable) { ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $externallyConnectable -PropertyName 'matches') } else { @() }
    }
}

function Get-FileTreePreview {
    param(
        [string]$BasePath,
        [int]$MaxFiles = 250
    )

    if ([string]::IsNullOrWhiteSpace($BasePath) -or -not (Test-Path -Path $BasePath -PathType Container)) {
        return @()
    }

    $results = Get-ChildItem -Path $BasePath -Recurse -File -ErrorAction SilentlyContinue |
        Select-Object -First $MaxFiles

    return $results | ForEach-Object {
        [PSCustomObject]@{
            RelativePath = $_.FullName.Substring($BasePath.Length).TrimStart('\')
            FullPath = $_.FullName
            Extension = $_.Extension
            Length = $_.Length
        }
    }
}

function ConvertFrom-StoreHtml {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Html,

        [Parameter(Mandatory = $true)]
        [string]$ExtensionId
    )

    $decodedHtml = [System.Net.WebUtility]::HtmlDecode($Html)

    function Normalize-StoreText {
        param(
            [string]$Value
        )

        if ([string]::IsNullOrWhiteSpace($Value)) {
            return $null
        }

        $withoutTags = [regex]::Replace($Value, '<[^>]+>', ' ')
        return ($withoutTags -replace '\s+', ' ').Trim()
    }

    function Normalize-StoreUrl {
        param(
            [string]$Value
        )

        if ([string]::IsNullOrWhiteSpace($Value)) {
            return $null
        }

        if ($Value.StartsWith('./')) {
            return "https://chromewebstore.google.com/$($Value.TrimStart('.','/'))"
        }

        if ($Value.StartsWith('/')) {
            return "https://chromewebstore.google.com$Value"
        }

        return $Value
    }

    $patterns = [ordered]@{
        Title = '(?s)<h1[^>]*>\s*(.*?)\s*</h1>'
        Rating = '(?s)(\d+(?:\.\d+)?)\s*out of 5'
        RatingsCount = '(?s)([\d.,]+[KMB]?)\s+ratings'
        UserCount = '(?s)([\d,]+)\s+users'
        Category = '(?is)<div class="F9iKBc">.*?<a[^>]*>Extension</a><a[^>]*>(.*?)</a>\s*[\d,]+\s+users'
        Version = '(?is)<li class="MqICNe ecmXy">.*?<div class="QDHp8e">Version</div>.*?<div class="nBZElf">(.*?)</div>'
        Updated = '(?is)<li class="MqICNe uBIrad">.*?<div class="QDHp8e">Updated</div>.*?<div>(.*?)</div>'
        Developer = '(?is)<li class="MqICNe yyjN4">.*?<div class="QDHp8e">Developer</div>.*?<div class="mdSapd">(.*?)</div>'
        PrivacyPolicy = '(?is)<a[^>]+href="(https://[^"]+)"[^>]*>\s*privacy policy\s*</a>'
        SupportUrl = '(?is)<a[^>]+href="([^"]+)"[^>]*>\s*Visit support hub\s*</a>'
        Website = '(?is)<li class="MqICNe yyjN4">.*?<a href="([^"]+)"[^>]*class="Qk4pd"[^>]*>.*?Website\s*</a>'
    }

    $result = [ordered]@{
        Id = $ExtensionId
        StoreUrl = "https://chromewebstore.google.com/detail/$ExtensionId"
        Title = $null
        Rating = $null
        RatingsCount = $null
        UserCount = $null
        Category = $null
        Version = $null
        Updated = $null
        Developer = $null
        Website = $null
        SupportUrl = $null
        PrivacyPolicy = $null
        FetchSucceeded = $true
    }

    foreach ($entry in $patterns.GetEnumerator()) {
        $match = [regex]::Match($decodedHtml, $entry.Value)
        if ($match.Success) {
            $value = $match.Groups[1].Value.Trim()
            if ($value) {
                if ($entry.Key -in @('PrivacyPolicy', 'SupportUrl', 'Website')) {
                    $result[$entry.Key] = Normalize-StoreUrl -Value $value
                }
                else {
                    $result[$entry.Key] = Normalize-StoreText -Value $value
                }
            }
        }
    }

    return [PSCustomObject]$result
}

function Get-ChromeWebStoreMetadata {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExtensionId,

        [string]$Locale = 'en-US'
    )

    $url = "https://chromewebstore.google.com/detail/${ExtensionId}?hl=${Locale}"

    try {
        $handler = [System.Net.Http.HttpClientHandler]::new()
        $handler.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate
        $client = [System.Net.Http.HttpClient]::new($handler)
        $client.Timeout = [TimeSpan]::FromSeconds(20)
        $client.DefaultRequestHeaders.Add('User-Agent', 'Chrome-Extension-Code-Viewer/1.0')
        $html = $client.GetStringAsync($url).GetAwaiter().GetResult()
        $client.Dispose()
        $handler.Dispose()
        return ConvertFrom-StoreHtml -Html $html -ExtensionId $ExtensionId
    }
    catch {
        return [PSCustomObject]@{
            Id = $ExtensionId
            StoreUrl = $url
            FetchSucceeded = $false
            Error = $_.Exception.Message
        }
    }
}

function Get-ChromeExtensionInventory {
    [CmdletBinding()]
    param(
        [string]$ChromeProfilePath,
        [string]$ChromeExtensionsPath,
        [switch]$IncludeStoreMetadata
    )

    $scanPaths = Resolve-ChromeScanPaths -ChromeProfilePath $ChromeProfilePath -ChromeExtensionsPath $ChromeExtensionsPath
    $ChromeProfilePath = $scanPaths.ChromeProfilePath
    $ChromeExtensionsPath = $scanPaths.ChromeExtensionsPath

    if (
        -not (Test-Path -Path $ChromeExtensionsPath -PathType Container) -and
        -not (Test-Path -Path $scanPaths.PreferencesPath -PathType Leaf) -and
        -not (Test-Path -Path $scanPaths.SecurePreferencesPath -PathType Leaf)
    ) {
        throw "Chrome profile was not found. Checked extensions path '$ChromeExtensionsPath' and profile preference files."
    }

    $settingsMap = Get-ProfileExtensionSettingsMap -ChromeProfilePath $ChromeProfilePath
    $candidateMap = [ordered]@{}

    if (Test-Path -Path $ChromeExtensionsPath -PathType Container) {
        foreach ($extensionFolder in (Get-ChildItem -Path $ChromeExtensionsPath -Directory | Sort-Object -Property Name)) {
            $latestVersionFolder = Get-LatestVersionFolder -ExtensionRoot $extensionFolder.FullName
            if (-not $latestVersionFolder) {
                continue
            }

            $manifestPath = Join-Path $latestVersionFolder.FullName 'manifest.json'
            if (-not (Test-Path -Path $manifestPath -PathType Leaf)) {
                continue
            }

            $settings = if ($settingsMap.ContainsKey($extensionFolder.Name)) { $settingsMap[$extensionFolder.Name] } else { $null }
            $candidateMap[$extensionFolder.Name] = [PSCustomObject]@{
                Id = $extensionFolder.Name
                FolderPath = $latestVersionFolder.FullName
                ExtensionRootPath = $extensionFolder.FullName
                ManifestPath = $manifestPath
                ProfileSettings = $settings
                ManifestFromProfile = $false
            }
        }
    }

    foreach ($extensionId in ($settingsMap.Keys | Sort-Object)) {
        $settings = $settingsMap[$extensionId]
        $preferencePath = Resolve-PreferenceExtensionPath -Settings $settings -ChromeProfilePath $ChromeProfilePath -ChromeExtensionsPath $ChromeExtensionsPath
        $preferenceManifestPath = if ($preferencePath) { Join-Path $preferencePath 'manifest.json' } else { $null }
        $hasPreferenceManifest = $preferenceManifestPath -and (Test-Path -Path $preferenceManifestPath -PathType Leaf)

        if ($candidateMap.Contains($extensionId)) {
            $candidateMap[$extensionId].ProfileSettings = $settings

            if ($hasPreferenceManifest -and -not (Test-PathInside -Path $preferencePath -ParentPath $ChromeExtensionsPath)) {
                $candidateMap[$extensionId].FolderPath = $preferencePath
                $candidateMap[$extensionId].ExtensionRootPath = $preferencePath
                $candidateMap[$extensionId].ManifestPath = $preferenceManifestPath
            }

            continue
        }

        $profileManifest = Get-ManifestPropertyValue -Manifest $settings -PropertyName 'manifest'
        if (-not $hasPreferenceManifest -and $null -eq $profileManifest) {
            continue
        }

        $candidateMap[$extensionId] = [PSCustomObject]@{
            Id = $extensionId
            FolderPath = $preferencePath
            ExtensionRootPath = $preferencePath
            ManifestPath = $preferenceManifestPath
            ProfileSettings = $settings
            ManifestFromProfile = -not $hasPreferenceManifest
        }
    }

    $extensions = foreach ($candidate in ($candidateMap.Values | Sort-Object -Property Id)) {
        $manifest = $null
        if ($candidate.ManifestPath -and (Test-Path -Path $candidate.ManifestPath -PathType Leaf)) {
            try {
                $manifest = Get-ManifestData -ManifestPath $candidate.ManifestPath
            }
            catch {
                Write-Warning "Skipping $($candidate.Id): unable to parse manifest.json"
                continue
            }
        }

        if ($null -eq $manifest) {
            $manifest = Get-ManifestPropertyValue -Manifest $candidate.ProfileSettings -PropertyName 'manifest'
        }

        if ($null -eq $manifest) {
            continue
        }

        $basePath = if ($candidate.FolderPath -and (Test-Path -Path $candidate.FolderPath -PathType Container)) { $candidate.FolderPath } else { $null }

        $rawName = Get-ManifestPropertyValue -Manifest $manifest -PropertyName 'name'
        $defaultLocale = Get-ManifestPropertyValue -Manifest $manifest -PropertyName 'default_locale'
        $rawDescription = Get-ManifestPropertyValue -Manifest $manifest -PropertyName 'description'
        $resolvedName = if ($basePath) { Resolve-LocalizedMessage -MessageToken ([string]$rawName) -ExtensionVersionPath $basePath -DefaultLocale ([string]$defaultLocale) } else { [string]$rawName }
        $resolvedDescription = if ($basePath) { Resolve-LocalizedMessage -MessageToken ([string]$rawDescription) -ExtensionVersionPath $basePath -DefaultLocale ([string]$defaultLocale) } else { [string]$rawDescription }
        $permissionSummary = Get-PermissionSummary -Manifest $manifest -BasePath $basePath -ProfileSettings $candidate.ProfileSettings
        $entryPointMap = Get-EntryPointMap -Manifest $manifest -BasePath $basePath
        $sourceInfo = Get-ExtensionSourceInfo -Settings $candidate.ProfileSettings -SourcePath $candidate.FolderPath -ChromeExtensionsPath $ChromeExtensionsPath
        $storeUrl = "https://chromewebstore.google.com/detail/$($candidate.Id)"
        $permissionRiskItems = @($permissionSummary.PermissionRiskItems)
        $criticalRiskCount = ($permissionRiskItems | Where-Object { [int]$_.Score -ge 5 } | Measure-Object).Count
        $highRiskPermissionCount = ($permissionRiskItems | Where-Object { [int]$_.Score -ge 4 } | Measure-Object).Count
        $mediumRiskPermissionCount = ($permissionRiskItems | Where-Object { [int]$_.Score -eq 3 } | Measure-Object).Count
        $contentScriptMatchCount = ($permissionSummary.ContentScriptMatches | Measure-Object).Count
        $riskScore = ($criticalRiskCount * 3) + ($highRiskPermissionCount * 2) + $mediumRiskPermissionCount

        if ($contentScriptMatchCount -gt 0) {
            $riskScore += 1
        }

        $riskLevel = if (
            $criticalRiskCount -gt 0 -or
            $riskScore -ge 8 -or
            ($permissionSummary.HasAllUrlsAccess -and $highRiskPermissionCount -gt 0) -or
            $highRiskPermissionCount -ge 3
        ) {
            'High'
        }
        elseif (
            $riskScore -ge 4 -or
            $permissionSummary.HasAllUrlsAccess -or
            $highRiskPermissionCount -gt 0
        ) {
            'Medium'
        }
        else {
            'Low'
        }

        $version = [string](Get-ManifestPropertyValue -Manifest $manifest -PropertyName 'version')
        if ([string]::IsNullOrWhiteSpace($version) -and $candidate.FolderPath) {
            $version = Split-Path -Path $candidate.FolderPath -Leaf
        }

        $manifestVersion = Get-ManifestPropertyValue -Manifest $manifest -PropertyName 'manifest_version'
        if ($null -eq $manifestVersion) {
            $manifestVersion = 0
        }

        $author = ConvertTo-DisplayText -Value (Get-ManifestPropertyValue -Manifest $manifest -PropertyName 'author')
        $homepageUrl = ConvertTo-DisplayText -Value (Get-ManifestPropertyValue -Manifest $manifest -PropertyName 'homepage_url')
        $updateUrl = ConvertTo-DisplayText -Value (Get-ManifestPropertyValue -Manifest $manifest -PropertyName 'update_url')

        $extension = [PSCustomObject]@{
            Id = $candidate.Id
            Name = $resolvedName
            Description = $resolvedDescription
            Version = $version
            ManifestVersion = [int]$manifestVersion
            Status = Get-ExtensionStatus -Settings $candidate.ProfileSettings
            Source = $sourceInfo.Source
            IsUnpacked = $sourceInfo.IsUnpacked
            FromWebStore = $sourceInfo.FromWebStore
            InstallLocation = $sourceInfo.InstallLocation
            Author = $author
            Website = $homepageUrl
            UpdateUrl = $updateUrl
            FolderPath = $candidate.FolderPath
            ExtensionRootPath = $candidate.ExtensionRootPath
            ManifestPath = $candidate.ManifestPath
            ManifestFromProfile = $candidate.ManifestFromProfile
            ChromeProfilePath = $ChromeProfilePath
            ChromeExtensionsPath = $ChromeExtensionsPath
            PreferencesPath = $scanPaths.PreferencesPath
            SecurePreferencesPath = $scanPaths.SecurePreferencesPath
            WebStoreUrl = $storeUrl
            Permissions = $permissionSummary
            EntryPoints = $entryPointMap
            FileTreePreview = Get-FileTreePreview -BasePath $basePath
            Risk = [PSCustomObject]@{
                Score = $riskScore
                Level = $riskLevel
                Reasons = @(
                    if ($criticalRiskCount -gt 0) { 'Critical permission or host access detected' }
                    elseif ($highRiskPermissionCount -gt 0) { 'High-risk permissions requested' }
                    if ($permissionSummary.HasAllUrlsAccess) { 'Broad host access detected' }
                    if ($contentScriptMatchCount -gt 0) { 'Injects content scripts into pages' }
                    if ($sourceInfo.IsUnpacked) { 'Loaded from an unpacked source path' }
                ) | Where-Object { $_ }
            }
            StoreMetadata = $null
        }

        if ($IncludeStoreMetadata -and ($extension.FromWebStore -eq $true -or $extension.Source -eq 'Chrome Web Store')) {
            $extension.StoreMetadata = Get-ChromeWebStoreMetadata -ExtensionId $extension.Id
        }

        $extension
    }

    return $extensions
}

function Open-ChromeExtensionResource {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('vscode', 'folder', 'store', 'file')]
        [string]$Action,

        [Parameter(Mandatory = $true)]
        [string]$Target
    )

    if ([string]::IsNullOrWhiteSpace($Target)) {
        throw "No target is available for action '$Action'."
    }

    switch ($Action) {
        'vscode' {
            if (-not (Test-Path -Path $Target -PathType Container)) {
                throw "Source folder not found: $Target"
            }

            $codeCommand = Get-Command -Name 'code' -ErrorAction SilentlyContinue
            if (-not $codeCommand) {
                throw 'The VS Code `code` CLI was not found on PATH.'
            }

            Start-Process -FilePath $codeCommand.Source -ArgumentList @($Target) | Out-Null
        }
        'folder' {
            if (-not (Test-Path -Path $Target -PathType Container)) {
                throw "Source folder not found: $Target"
            }

            Start-Process -FilePath 'explorer.exe' -ArgumentList @($Target) | Out-Null
        }
        'store' {
            Start-Process -FilePath $Target | Out-Null
        }
        'file' {
            if (-not (Test-Path -Path $Target -PathType Leaf)) {
                throw "File not found: $Target"
            }

            Start-Process -FilePath 'explorer.exe' -ArgumentList @("/select,$Target") | Out-Null
        }
    }
}

function Write-JsonResponse {
    param(
        [Parameter(Mandatory = $true)]
        [System.Net.HttpListenerResponse]$Response,

        [Parameter(Mandatory = $true)]
        $Body,

        [int]$StatusCode = 200
    )

    $json = $Body | ConvertTo-Json -Depth 8
    $buffer = [System.Text.Encoding]::UTF8.GetBytes($json)
    $Response.StatusCode = $StatusCode
    $Response.ContentType = 'application/json; charset=utf-8'
    $Response.ContentEncoding = [System.Text.Encoding]::UTF8
    $Response.ContentLength64 = $buffer.Length
    $Response.OutputStream.Write($buffer, 0, $buffer.Length)
    $Response.OutputStream.Close()
}

function Write-TextResponse {
    param(
        [Parameter(Mandatory = $true)]
        [System.Net.HttpListenerResponse]$Response,

        [Parameter(Mandatory = $true)]
        [string]$Body,

        [string]$ContentType = 'text/plain; charset=utf-8',

        [int]$StatusCode = 200
    )

    $buffer = [System.Text.Encoding]::UTF8.GetBytes($Body)
    $Response.StatusCode = $StatusCode
    $Response.ContentType = $ContentType
    $Response.ContentEncoding = [System.Text.Encoding]::UTF8
    $Response.ContentLength64 = $buffer.Length
    $Response.OutputStream.Write($buffer, 0, $buffer.Length)
    $Response.OutputStream.Close()
}

function Get-RequestJsonBody {
    param(
        [Parameter(Mandatory = $true)]
        [System.Net.HttpListenerRequest]$Request
    )

    if (-not $Request.HasEntityBody) {
        return $null
    }

    $reader = [System.IO.StreamReader]::new($Request.InputStream, $Request.ContentEncoding)
    try {
        $body = $reader.ReadToEnd()
        if ([string]::IsNullOrWhiteSpace($body)) {
            return $null
        }

        return $body | ConvertFrom-Json
    }
    finally {
        $reader.Dispose()
    }
}

function Test-RunningChromeExtensionViewer {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Url
    )

    try {
        $client = [System.Net.Http.HttpClient]::new()
        $client.Timeout = [TimeSpan]::FromSeconds(2)
        $html = $client.GetStringAsync($Url).GetAwaiter().GetResult()
        $client.Dispose()

        return $html -match '<title>Chrome Extension Viewer</title>'
    }
    catch {
        return $false
    }
}

function Start-ChromeExtensionViewer {
    [CmdletBinding()]
    param(
        [string]$ChromeProfilePath,
        [string]$ChromeExtensionsPath,
        [int]$Port = 8765,
        [switch]$NoBrowser
    )

    $moduleRoot = Split-Path -Path $PSScriptRoot -Parent
    $webRoot = Join-Path $moduleRoot 'web'
    $scanPaths = Resolve-ChromeScanPaths -ChromeProfilePath $ChromeProfilePath -ChromeExtensionsPath $ChromeExtensionsPath
    $inventoryParameters = @{
        ChromeProfilePath = $scanPaths.ChromeProfilePath
        ChromeExtensionsPath = $scanPaths.ChromeExtensionsPath
    }

    if (-not (Test-Path -Path $webRoot -PathType Container)) {
        throw "Web root not found: $webRoot"
    }

    $cache = @{}
    $cache.Context = [PSCustomObject]@{
        ChromeProfilePath = $scanPaths.ChromeProfilePath
        ChromeExtensionsPath = $scanPaths.ChromeExtensionsPath
        PreferencesPath = $scanPaths.PreferencesPath
        SecurePreferencesPath = $scanPaths.SecurePreferencesPath
        Port = $Port
        StartedAt = (Get-Date).ToString('o')
    }

    Write-Host ''
    Write-Host 'Chrome Extension Viewer'
    Write-Host "Scanning profile: $($scanPaths.ChromeProfilePath)"
    Write-Host "Extensions folder: $($scanPaths.ChromeExtensionsPath)"
    $cache.Extensions = @(Get-ChromeExtensionInventory @inventoryParameters)
    Write-Host "Found $($cache.Extensions.Count) extension(s)."

    $prefix = "http://localhost:$Port/"
    $listener = [System.Net.HttpListener]::new()
    $listenerStarted = $false
    $listener.Prefixes.Add($prefix)

    try {
        $listener.Start()
        $listenerStarted = $true
    }
    catch {
        $startMessage = $_.Exception.Message

        if ($startMessage -match 'conflicts with an existing registration' -and (Test-RunningChromeExtensionViewer -Url $prefix)) {
            Write-Host "Chrome Extension Viewer is already running at $prefix"
            if (-not $NoBrowser) {
                Start-Process -FilePath $prefix | Out-Null
            }

            return
        }

        throw "Failed to start Chrome Extension Viewer on $prefix $startMessage Try a different port with -Port, for example: .\Start.ps1 -Port 8766"
    }

    if (-not $NoBrowser) {
        Start-Process -FilePath $prefix | Out-Null
    }

    Write-Host "Open: $prefix"
    Write-Host 'Keep this PowerShell window open. Press Ctrl+C to stop.'

    try {
        while ($listener.IsListening) {
            $context = $listener.GetContext()
            $request = $context.Request
            $response = $context.Response
            $path = $request.Url.AbsolutePath

            try {
                switch -Regex ($path) {
                    '^/$' {
                        $html = Get-Content -Path (Join-Path $webRoot 'index.html') -Raw -Encoding UTF8
                        Write-TextResponse -Response $response -Body $html -ContentType 'text/html; charset=utf-8'
                        continue
                    }
                    '^/styles.css$' {
                        $css = Get-Content -Path (Join-Path $webRoot 'styles.css') -Raw -Encoding UTF8
                        Write-TextResponse -Response $response -Body $css -ContentType 'text/css; charset=utf-8'
                        continue
                    }
                    '^/app.js$' {
                        $js = Get-Content -Path (Join-Path $webRoot 'app.js') -Raw -Encoding UTF8
                        Write-TextResponse -Response $response -Body $js -ContentType 'application/javascript; charset=utf-8'
                        continue
                    }
                    '^/api/extensions$' {
                        $refresh = $request.QueryString['refresh']
                        if ($refresh -eq 'true') {
                            Write-Host "Refreshing scan: $($scanPaths.ChromeProfilePath)"
                            $cache.Extensions = @(Get-ChromeExtensionInventory @inventoryParameters)
                            $cache.Context.StartedAt = (Get-Date).ToString('o')
                            Write-Host "Found $($cache.Extensions.Count) extension(s)."
                        }

                        Write-JsonResponse -Response $response -Body $cache.Extensions
                        continue
                    }
                    '^/api/context$' {
                        Write-JsonResponse -Response $response -Body $cache.Context
                        continue
                    }
                    '^/api/extensions/([a-z]{32})/store$' {
                        $extensionId = $Matches[1]
                        $extension = $cache.Extensions | Where-Object { $_.Id -eq $extensionId } | Select-Object -First 1
                        if (-not $extension) {
                            Write-JsonResponse -Response $response -Body @{ error = 'Extension not found.' } -StatusCode 404
                            continue
                        }

                        if (-not $extension.StoreMetadata -or -not $extension.StoreMetadata.FetchSucceeded) {
                            $extension.StoreMetadata = Get-ChromeWebStoreMetadata -ExtensionId $extensionId
                        }

                        Write-JsonResponse -Response $response -Body $extension.StoreMetadata
                        continue
                    }
                    '^/api/extensions/([a-z]{32})/open/(vscode|folder|store)$' {
                        if ($request.HttpMethod -ne 'POST') {
                            Write-JsonResponse -Response $response -Body @{ error = 'Method not allowed.' } -StatusCode 405
                            continue
                        }

                        $extensionId = $Matches[1]
                        $action = $Matches[2]
                        $extension = $cache.Extensions | Where-Object { $_.Id -eq $extensionId } | Select-Object -First 1
                        if (-not $extension) {
                            Write-JsonResponse -Response $response -Body @{ error = 'Extension not found.' } -StatusCode 404
                            continue
                        }

                        $target = switch ($action) {
                            'vscode' { $extension.FolderPath }
                            'folder' { $extension.FolderPath }
                            'store' { $extension.WebStoreUrl }
                        }

                        Open-ChromeExtensionResource -Action $action -Target $target
                        Write-JsonResponse -Response $response -Body @{ ok = $true }
                        continue
                    }
                    '^/api/extensions/([a-z]{32})/open/file$' {
                        if ($request.HttpMethod -ne 'POST') {
                            Write-JsonResponse -Response $response -Body @{ error = 'Method not allowed.' } -StatusCode 405
                            continue
                        }

                        $extensionId = $Matches[1]
                        $extension = $cache.Extensions | Where-Object { $_.Id -eq $extensionId } | Select-Object -First 1
                        if (-not $extension) {
                            Write-JsonResponse -Response $response -Body @{ error = 'Extension not found.' } -StatusCode 404
                            continue
                        }

                        $payload = Get-RequestJsonBody -Request $request
                        $relativePath = if ($null -ne $payload) { [string]$payload.relativePath } else { $null }
                        if ([string]::IsNullOrWhiteSpace($relativePath) -or [string]::IsNullOrWhiteSpace($extension.FolderPath)) {
                            Write-JsonResponse -Response $response -Body @{ error = 'File path is required.' } -StatusCode 400
                            continue
                        }

                        $target = Join-Path $extension.FolderPath $relativePath
                        if (-not (Test-PathInside -Path $target -ParentPath $extension.FolderPath)) {
                            Write-JsonResponse -Response $response -Body @{ error = 'File path is outside the extension source folder.' } -StatusCode 400
                            continue
                        }

                        Open-ChromeExtensionResource -Action 'file' -Target $target
                        Write-JsonResponse -Response $response -Body @{ ok = $true }
                        continue
                    }
                    default {
                        Write-TextResponse -Response $response -Body 'Not found.' -StatusCode 404
                    }
                }
            }
            catch {
                Write-JsonResponse -Response $response -Body @{ error = $_.Exception.Message } -StatusCode 500
            }
        }
    }
    finally {
        if ($listenerStarted) {
            try {
                if ($listener.IsListening) {
                    $listener.Stop()
                }
            }
            catch {
            }
        }

        try {
            $listener.Close()
        }
        catch {
        }
    }
}

Export-ModuleMember -Function Get-ChromeExtensionInventory, Get-ChromeWebStoreMetadata, Open-ChromeExtensionResource, Start-ChromeExtensionViewer
