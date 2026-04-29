Set-StrictMode -Version Latest
Add-Type -AssemblyName System.Net.Http

$script:HighRiskPermissions = @(
    'debugger',
    'declarativeNetRequest',
    'declarativeNetRequestWithHostAccess',
    'desktopCapture',
    'downloads',
    'history',
    'management',
    'nativeMessaging',
    'proxy',
    'scripting',
    'tabs',
    'webNavigation',
    'webRequest',
    'webRequestBlocking'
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
        [psobject]$Manifest,

        [Parameter(Mandatory = $true)]
        [string]$PropertyName
    )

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

    if ($Value -is [psobject] -and $Value.PSObject.Properties.Count -gt 0 -and -not ($Value -is [string])) {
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

        if ($item -is [psobject] -and $item.PSObject.Properties.Count -gt 0) {
            continue
        }

        $stringValue = [string]$item
        if (-not [string]::IsNullOrWhiteSpace($stringValue)) {
            [void]$result.Add($stringValue)
        }
    }

    return $result.ToArray()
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

        $candidatePath = Join-Path $BasePath $relativePath
        $exists = Test-Path -Path $candidatePath -PathType Leaf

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
        [string]$BasePath
    )

    $permissions = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'permissions')
    $hostPermissions = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'host_permissions')
    $optionalPermissions = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'optional_permissions')
    $optionalHostPermissions = ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'optional_host_permissions')
    $externallyConnectable = Get-ManifestPropertyValue -Manifest $Manifest -PropertyName 'externally_connectable'

    $contentMatches = New-Object System.Collections.Generic.List[string]
    foreach ($contentScript in (Get-ContentScriptEntries -Manifest $Manifest -BasePath $BasePath)) {
        foreach ($pattern in $contentScript.Matches) {
            [void]$contentMatches.Add($pattern)
        }
    }

    $allHostPatterns = @($hostPermissions + $optionalHostPermissions + ($contentMatches.ToArray())) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique
    $highRiskPermissions = $permissions | Where-Object { $script:HighRiskPermissions -contains $_ } | Select-Object -Unique
    $allUrlsAccess = $allHostPatterns | Where-Object { $_ -match '<all_urls>|https?://\*/\*|\*://\*/\*' }

    return [PSCustomObject]@{
        Permissions = $permissions
        HostPermissions = $hostPermissions
        OptionalPermissions = $optionalPermissions
        OptionalHostPermissions = $optionalHostPermissions
        ContentScriptMatches = $contentMatches.ToArray() | Select-Object -Unique
        HighRiskPermissions = $highRiskPermissions
        HasAllUrlsAccess = (($allUrlsAccess | Measure-Object).Count -gt 0)
        ExternallyConnectableMatches = if ($externallyConnectable) { ConvertTo-StringArray -Value (Get-ManifestPropertyValue -Manifest $externallyConnectable -PropertyName 'matches') } else { @() }
    }
}

function Get-FileTreePreview {
    param(
        [string]$BasePath,
        [int]$MaxFiles = 250
    )

    $results = Get-ChildItem -Path $BasePath -Recurse -File -ErrorAction SilentlyContinue |
        Select-Object -First $MaxFiles

    return $results | ForEach-Object {
        [PSCustomObject]@{
            RelativePath = $_.FullName.Substring($BasePath.Length).TrimStart('\')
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
        [string]$ChromeExtensionsPath = (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data\Default\Extensions'),
        [switch]$IncludeStoreMetadata
    )

    if (-not (Test-Path -Path $ChromeExtensionsPath -PathType Container)) {
        throw "Chrome extensions path not found: $ChromeExtensionsPath"
    }

    $extensions = foreach ($extensionFolder in (Get-ChildItem -Path $ChromeExtensionsPath -Directory | Sort-Object -Property Name)) {
        $latestVersionFolder = Get-LatestVersionFolder -ExtensionRoot $extensionFolder.FullName
        if (-not $latestVersionFolder) {
            continue
        }

        $manifestPath = Join-Path $latestVersionFolder.FullName 'manifest.json'
        if (-not (Test-Path -Path $manifestPath -PathType Leaf)) {
            continue
        }

        try {
            $manifest = Get-ManifestData -ManifestPath $manifestPath
        }
        catch {
            Write-Warning "Skipping $($extensionFolder.Name): unable to parse manifest.json"
            continue
        }

        $rawName = Get-ManifestPropertyValue -Manifest $manifest -PropertyName 'name'
        $defaultLocale = Get-ManifestPropertyValue -Manifest $manifest -PropertyName 'default_locale'
        $rawDescription = Get-ManifestPropertyValue -Manifest $manifest -PropertyName 'description'
        $resolvedName = Resolve-LocalizedMessage -MessageToken ([string]$rawName) -ExtensionVersionPath $latestVersionFolder.FullName -DefaultLocale ([string]$defaultLocale)
        $resolvedDescription = Resolve-LocalizedMessage -MessageToken ([string]$rawDescription) -ExtensionVersionPath $latestVersionFolder.FullName -DefaultLocale ([string]$defaultLocale)
        $permissionSummary = Get-PermissionSummary -Manifest $manifest -BasePath $latestVersionFolder.FullName
        $entryPointMap = Get-EntryPointMap -Manifest $manifest -BasePath $latestVersionFolder.FullName
        $storeUrl = "https://chromewebstore.google.com/detail/$($extensionFolder.Name)"
        $riskScore = 0
        $highRiskPermissionCount = ($permissionSummary.HighRiskPermissions | Measure-Object).Count
        $contentScriptMatchCount = ($permissionSummary.ContentScriptMatches | Measure-Object).Count

        $riskScore += $highRiskPermissionCount * 2
        if ($permissionSummary.HasAllUrlsAccess) {
            $riskScore += 3
        }
        if ($contentScriptMatchCount -gt 0) {
            $riskScore += 1
        }

        $riskLevel = if (
            $riskScore -ge 7 -or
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

        $extension = [PSCustomObject]@{
            Id = $extensionFolder.Name
            Name = $resolvedName
            Description = $resolvedDescription
            Version = $latestVersionFolder.Name
            ManifestVersion = [int](Get-ManifestPropertyValue -Manifest $manifest -PropertyName 'manifest_version')
            FolderPath = $latestVersionFolder.FullName
            ExtensionRootPath = $extensionFolder.FullName
            ManifestPath = $manifestPath
            WebStoreUrl = $storeUrl
            Permissions = $permissionSummary
            EntryPoints = $entryPointMap
            FileTreePreview = Get-FileTreePreview -BasePath $latestVersionFolder.FullName
            Risk = [PSCustomObject]@{
                Score = $riskScore
                Level = $riskLevel
                Reasons = @(
                    if ($highRiskPermissionCount -gt 0) { 'High-risk permissions requested' }
                    if ($permissionSummary.HasAllUrlsAccess) { 'Broad host access detected' }
                    if ($contentScriptMatchCount -gt 0) { 'Injects content scripts into pages' }
                ) | Where-Object { $_ }
            }
            StoreMetadata = $null
        }

        if ($IncludeStoreMetadata) {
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
        [ValidateSet('vscode', 'folder', 'store')]
        [string]$Action,

        [Parameter(Mandatory = $true)]
        [string]$Target
    )

    switch ($Action) {
        'vscode' {
            $codeCommand = Get-Command -Name 'code' -ErrorAction SilentlyContinue
            if (-not $codeCommand) {
                throw 'The VS Code `code` CLI was not found on PATH.'
            }

            Start-Process -FilePath $codeCommand.Source -ArgumentList @($Target) | Out-Null
        }
        'folder' {
            Start-Process -FilePath 'explorer.exe' -ArgumentList @($Target) | Out-Null
        }
        'store' {
            Start-Process -FilePath $Target | Out-Null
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
        [string]$ChromeExtensionsPath = (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data\Default\Extensions'),
        [int]$Port = 8765,
        [switch]$NoBrowser
    )

    $moduleRoot = Split-Path -Path $PSScriptRoot -Parent
    $webRoot = Join-Path $moduleRoot 'web'

    if (-not (Test-Path -Path $webRoot -PathType Container)) {
        throw "Web root not found: $webRoot"
    }

    $cache = @{}
    $cache.Context = [PSCustomObject]@{
        ChromeExtensionsPath = $ChromeExtensionsPath
        Port = $Port
        StartedAt = (Get-Date).ToString('o')
    }

    Write-Host ''
    Write-Host 'Chrome Extension Viewer'
    Write-Host "Scanning: $ChromeExtensionsPath"
    $cache.Extensions = @(Get-ChromeExtensionInventory -ChromeExtensionsPath $ChromeExtensionsPath)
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

        throw "Failed to start Chrome Extension Viewer on $prefix $startMessage Try a different port with -Port, for example: .\Start-ChromeExtensionViewer.ps1 -Port 8766"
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
                            Write-Host "Refreshing scan: $ChromeExtensionsPath"
                            $cache.Extensions = @(Get-ChromeExtensionInventory -ChromeExtensionsPath $ChromeExtensionsPath)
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
