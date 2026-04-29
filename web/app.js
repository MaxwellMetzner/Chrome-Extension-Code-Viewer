const state = {
    extensions: [],
    filtered: [],
    selectedId: null,
    context: null,
    phase: "idle",
    lastError: null,
};

const extensionList = document.getElementById("extensionList");
const detailPanel = document.getElementById("detailPanel");
const searchInput = document.getElementById("searchInput");
const riskFilter = document.getElementById("riskFilter");
const manifestFilter = document.getElementById("manifestFilter");
const refreshButton = document.getElementById("refreshButton");
const cardTemplate = document.getElementById("extensionCardTemplate");
const sourceLine = document.getElementById("sourceLine");
const scanStatus = document.getElementById("scanStatus");
const scanStepText = document.getElementById("scanStepText");
const findingsStepText = document.getElementById("findingsStepText");
const inspectStepText = document.getElementById("inspectStepText");
const findingsBand = document.getElementById("findingsBand");
const resultsCount = document.getElementById("resultsCount");

const riskOrder = {
    High: 3,
    Medium: 2,
    Low: 1,
};

function escapeHtml(value) {
    return String(value ?? "")
        .replaceAll("&", "&amp;")
        .replaceAll("<", "&lt;")
        .replaceAll(">", "&gt;")
        .replaceAll('"', "&quot;");
}

function asArray(value) {
    if (Array.isArray(value)) {
        return value.filter((item) => item !== null && item !== undefined);
    }

    if (value === null || value === undefined || value === "") {
        return [];
    }

    if (typeof value === "object") {
        return [];
    }

    return [value];
}

function uniqueStrings(items) {
    const seen = new Set();
    const results = [];

    for (const item of asArray(items)) {
        const value = String(item ?? "").trim();
        if (!value || seen.has(value)) {
            continue;
        }

        seen.add(value);
        results.push(value);
    }

    return results;
}

function plural(count, singular, pluralWord = `${singular}s`) {
    return count === 1 ? singular : pluralWord;
}

function lowerFirst(value) {
    const text = String(value ?? "");
    return text ? `${text.charAt(0).toLowerCase()}${text.slice(1)}` : text;
}

function upperFirst(value) {
    const text = String(value ?? "");
    return text ? `${text.charAt(0).toUpperCase()}${text.slice(1)}` : text;
}

function humanList(items, limit = 4, emptyText = "none") {
    const values = uniqueStrings(items);

    if (values.length === 0) {
        return emptyText;
    }

    const shown = values.slice(0, limit);
    const remaining = values.length - shown.length;

    if (remaining > 0) {
        shown.push(`${remaining} more`);
    }

    if (shown.length === 1) {
        return shown[0];
    }

    if (shown.length === 2) {
        return `${shown[0]} and ${shown[1]}`;
    }

    return `${shown.slice(0, -1).join(", ")}, and ${shown[shown.length - 1]}`;
}

function getName(extension) {
    return extension?.Name || extension?.Id || "Unnamed extension";
}

function getRiskLevel(extension) {
    return extension?.Risk?.Level || "Low";
}

function getRiskReasons(extension) {
    return uniqueStrings(extension?.Risk?.Reasons);
}

function getSensitivePermissions(extension) {
    return uniqueStrings(extension?.Permissions?.HighRiskPermissions);
}

function getDeclaredPermissions(extension) {
    return uniqueStrings(extension?.Permissions?.Permissions);
}

function getHostPatterns(extension) {
    return uniqueStrings([
        ...asArray(extension?.Permissions?.HostPermissions),
        ...asArray(extension?.Permissions?.OptionalHostPermissions),
        ...asArray(extension?.Permissions?.ContentScriptMatches),
    ]);
}

function hasBroadHostAccess(extension) {
    return Boolean(extension?.Permissions?.HasAllUrlsAccess);
}

function getContentScriptCount(extension) {
    return asArray(extension?.EntryPoints?.ContentScripts).length;
}

function getEntryPointLabels(extension) {
    const entryPoints = extension?.EntryPoints || {};
    const labels = [];

    if (entryPoints.Popup) labels.push("popup");
    if (entryPoints.OptionsPage) labels.push("options page");
    if (entryPoints.ServiceWorker) labels.push("service worker");
    if (entryPoints.BackgroundPage) labels.push("background page");
    if (asArray(entryPoints.BackgroundScripts).length) labels.push("background scripts");
    if (entryPoints.DevToolsPage) labels.push("DevTools page");
    if (entryPoints.SidePanel) labels.push("side panel");
    if (asArray(entryPoints.ChromeUrlOverrides).length) labels.push("Chrome page override");
    if (asArray(entryPoints.SandboxPages).length) labels.push("sandbox pages");

    const contentScriptCount = getContentScriptCount(extension);
    if (contentScriptCount > 0) {
        labels.push(`${contentScriptCount} content script ${plural(contentScriptCount, "group")}`);
    }

    if (asArray(entryPoints.WebAccessibleResources).length) {
        labels.push("web-accessible resources");
    }

    return labels;
}

function hostAccessPhrase(extension) {
    const hostPatterns = getHostPatterns(extension);

    if (hasBroadHostAccess(extension)) {
        return "host access is broad across websites";
    }

    if (hostPatterns.length > 0) {
        return `host access includes ${humanList(hostPatterns, 3)}`;
    }

    return "no explicit host access was declared";
}

function buildFindingSentence(extension) {
    const name = getName(extension);
    const riskLevel = getRiskLevel(extension);
    const reasons = getRiskReasons(extension).map(lowerFirst);
    const sensitivePermissions = getSensitivePermissions(extension);
    const entryPoints = getEntryPointLabels(extension);

    const firstSentence = reasons.length
        ? `${name} is ${riskLevel.toLowerCase()} risk because ${humanList(reasons, 3)}.`
        : `${name} is ${riskLevel.toLowerCase()} risk with no obvious high-risk indicators in the manifest.`;

    const supportingParts = [hostAccessPhrase(extension)];

    if (sensitivePermissions.length > 0) {
        supportingParts.push(`sensitive permissions include ${humanList(sensitivePermissions, 4)}`);
    }

    if (entryPoints.length > 0) {
        supportingParts.push(`main surfaces are ${humanList(entryPoints, 4)}`);
    }
    else {
        supportingParts.push("no popup, background, or content script entry point was declared");
    }

    return `${firstSentence} ${upperFirst(supportingParts.join("; "))}.`;
}

function buildReviewNotes(extension) {
    const notes = [];
    const sensitivePermissions = getSensitivePermissions(extension);
    const contentScriptMatches = uniqueStrings(extension?.Permissions?.ContentScriptMatches);
    const entryPoints = getEntryPointLabels(extension);

    if (sensitivePermissions.length > 0) {
        notes.push(`Review code paths that use ${humanList(sensitivePermissions, 5)} before trusting this extension with sensitive browsing data.`);
    }

    if (hasBroadHostAccess(extension)) {
        notes.push("Broad host access means this extension can potentially interact with many websites, so the content scripts and background worker deserve the first pass.");
    }
    else if (contentScriptMatches.length > 0) {
        notes.push(`Content scripts are limited to ${humanList(contentScriptMatches, 4)}, which narrows where page injection should happen.`);
    }

    if (Number(extension?.ManifestVersion) === 2) {
        notes.push("This is a Manifest V2 extension, so background behavior may be long-running and worth checking carefully.");
    }

    if (entryPoints.length > 0) {
        notes.push(`Start the source review at ${humanList(entryPoints, 5)}.`);
    }

    if (notes.length === 0) {
        notes.push("The manifest is quiet: no broad host access, no sensitive permissions, and no obvious page-injection surface showed up in the scan.");
    }

    return notes;
}

function renderWorkflow() {
    const steps = document.querySelectorAll("[data-workflow-step]");
    const hasLoaded = state.phase === "loaded";
    const hasSelection = Boolean(state.selectedId);

    steps.forEach((step) => {
        step.classList.remove("is-active", "is-complete");
    });

    if (state.phase === "loading" || state.phase === "idle" || state.phase === "error") {
        document.querySelector('[data-workflow-step="scan"]').classList.add("is-active");
    }
    else if (hasSelection) {
        document.querySelector('[data-workflow-step="scan"]').classList.add("is-complete");
        document.querySelector('[data-workflow-step="findings"]').classList.add("is-complete");
        document.querySelector('[data-workflow-step="inspect"]').classList.add("is-active");
    }
    else if (hasLoaded) {
        document.querySelector('[data-workflow-step="scan"]').classList.add("is-complete");
        document.querySelector('[data-workflow-step="findings"]').classList.add("is-active");
    }

    const scanPath = state.context?.ChromeExtensionsPath || "the configured Chrome extensions folder";
    sourceLine.textContent = `Source: ${scanPath}`;

    if (state.phase === "loading") {
        scanStepText.textContent = "Scanning local extension manifests.";
        findingsStepText.textContent = "Waiting for scan results.";
        inspectStepText.textContent = "Select a finding after the scan.";
        scanStatus.textContent = "Scanning installed extensions...";
        return;
    }

    if (state.phase === "error") {
        scanStepText.textContent = "Scan needs attention.";
        findingsStepText.textContent = "No findings are available.";
        inspectStepText.textContent = "Evidence is unavailable until a scan succeeds.";
        scanStatus.textContent = state.lastError || "The scan could not complete.";
        return;
    }

    if (hasLoaded) {
        const total = state.extensions.length;
        scanStepText.textContent = `Scanned ${total} ${plural(total, "extension")}.`;
        findingsStepText.textContent = `${state.filtered.length} ${plural(state.filtered.length, "finding")} visible.`;
        inspectStepText.textContent = hasSelection ? `Inspecting ${getName(state.extensions.find((item) => item.Id === state.selectedId))}.` : "Choose a finding to inspect.";
        scanStatus.textContent = total > 0 ? "Scan complete. Review the findings below." : "Scan complete. No installed extensions were found in this profile.";
        return;
    }

    scanStepText.textContent = "Read the local Chrome profile.";
    findingsStepText.textContent = "See the full result set in plain language.";
    inspectStepText.textContent = "Open one extension for files, permissions, and store data.";
    scanStatus.textContent = "";
}

function renderFindingsBand() {
    if (state.phase === "loading") {
        findingsBand.innerHTML = `
            <div class="summary-block">
                <div class="summary-copy">
                    <h2>Scanning</h2>
                    <p>The local PowerShell server is reading extension manifests, permissions, and entry points.</p>
                </div>
            </div>
        `;
        return;
    }

    if (state.phase === "error") {
        findingsBand.innerHTML = `
            <div class="notice">
                <h2>Scan did not finish</h2>
                <p>${escapeHtml(state.lastError || "Unknown scan error.")}</p>
            </div>
        `;
        return;
    }

    if (state.phase !== "loaded") {
        findingsBand.innerHTML = "";
        return;
    }

    const total = state.extensions.length;
    const high = state.extensions.filter((item) => getRiskLevel(item) === "High").length;
    const medium = state.extensions.filter((item) => getRiskLevel(item) === "Medium").length;
    const low = state.extensions.filter((item) => getRiskLevel(item) === "Low").length;
    const broad = state.extensions.filter(hasBroadHostAccess).length;
    const contentScripts = state.extensions.filter((item) => getContentScriptCount(item) > 0).length;
    const sensitive = state.extensions.filter((item) => getSensitivePermissions(item).length > 0).length;
    const manifestV2 = state.extensions.filter((item) => Number(item.ManifestVersion) === 2).length;
    const priority = state.extensions
        .filter((item) => getRiskLevel(item) === "High" || getRiskLevel(item) === "Medium")
        .sort(sortByRiskThenName);

    if (total === 0) {
        findingsBand.innerHTML = `
            <div class="summary-block">
                <div class="summary-copy">
                    <h2>Findings</h2>
                    <p>No installed extensions were found in the scanned Chrome profile.</p>
                </div>
            </div>
        `;
        return;
    }

    const firstLook = priority.length > 0
        ? `${priority.length} ${plural(priority.length, "extension")} should get the first look: ${humanList(priority.map(getName), 4)}.`
        : "No extension landed in the high or medium risk groups.";

    const accessSummary = broad > 0
        ? `${broad} ${plural(broad, "extension")} request broad host access across websites.`
        : "No extension requested broad all-sites host access.";

    const contentSummary = contentScripts > 0
        ? `${contentScripts} ${plural(contentScripts, "extension")} inject content scripts into web pages.`
        : "No extension declared content scripts.";

    const manifestSummary = manifestV2 > 0
        ? `${manifestV2} ${plural(manifestV2, "extension")} still use Manifest V2.`
        : "The scanned extensions are Manifest V3 or did not report a legacy manifest.";

    findingsBand.innerHTML = `
        <div class="summary-block">
            <div class="summary-copy">
                <h2>Findings</h2>
                <p>The scan found ${total} installed ${plural(total, "extension")}: ${high} high risk, ${medium} medium risk, and ${low} low risk.</p>
                <p>${escapeHtml(firstLook)} ${escapeHtml(accessSummary)} ${escapeHtml(contentSummary)} ${escapeHtml(manifestSummary)}</p>
            </div>
            <div class="summary-grid" aria-label="Finding counts">
                <div class="summary-item"><strong>${total}</strong><span>Total extensions</span></div>
                <div class="summary-item"><strong>${high + medium}</strong><span>Need first look</span></div>
                <div class="summary-item"><strong>${broad}</strong><span>Broad host access</span></div>
                <div class="summary-item"><strong>${sensitive}</strong><span>Sensitive permissions</span></div>
            </div>
        </div>
    `;
}

function sortByRiskThenName(left, right) {
    const riskDelta = (riskOrder[getRiskLevel(right)] || 0) - (riskOrder[getRiskLevel(left)] || 0);
    if (riskDelta !== 0) {
        return riskDelta;
    }

    return getName(left).localeCompare(getName(right));
}

function applyFilters() {
    const query = searchInput.value.trim().toLowerCase();
    const risk = riskFilter.value;
    const manifest = manifestFilter.value;

    state.filtered = state.extensions.filter((extension) => {
        const haystack = [
            getName(extension),
            extension.Id,
            extension.Description,
            buildFindingSentence(extension),
            ...getDeclaredPermissions(extension),
            ...getSensitivePermissions(extension),
            ...getHostPatterns(extension),
            ...getEntryPointLabels(extension),
        ].join(" ").toLowerCase();

        const matchesQuery = !query || haystack.includes(query);
        const matchesRisk = risk === "all" || getRiskLevel(extension) === risk;
        const matchesManifest = manifest === "all" || String(extension.ManifestVersion) === manifest;

        return matchesQuery && matchesRisk && matchesManifest;
    }).sort(sortByRiskThenName);

    if (!state.filtered.some((item) => item.Id === state.selectedId)) {
        state.selectedId = state.filtered[0]?.Id ?? null;
    }

    renderWorkflow();
    renderFindingsBand();
    renderList();
    renderDetail();
}

function renderList() {
    extensionList.innerHTML = "";

    if (state.phase === "loading") {
        resultsCount.textContent = "Scan in progress.";
        extensionList.innerHTML = '<div class="notice">Results will appear here when the scan finishes.</div>';
        return;
    }

    if (state.phase === "error") {
        resultsCount.textContent = "No results available.";
        extensionList.innerHTML = `<div class="notice">${escapeHtml(state.lastError || "Scan failed.")}</div>`;
        return;
    }

    resultsCount.textContent = `${state.filtered.length} of ${state.extensions.length} ${plural(state.extensions.length, "finding")} shown.`;

    if (state.filtered.length === 0) {
        extensionList.innerHTML = '<div class="notice">No findings match the current filters.</div>';
        return;
    }

    for (const extension of state.filtered) {
        const fragment = cardTemplate.content.cloneNode(true);
        const card = fragment.querySelector(".result-row");
        const name = fragment.querySelector(".extension-name");
        const risk = fragment.querySelector(".risk-badge");
        const meta = fragment.querySelector(".extension-meta");
        const finding = fragment.querySelector(".extension-finding");
        const footnotes = fragment.querySelector(".result-footnotes");
        const permissionCount = getDeclaredPermissions(extension).length;
        const hostPatternCount = getHostPatterns(extension).length;
        const entryPointCount = getEntryPointLabels(extension).length;
        const riskLevel = getRiskLevel(extension);

        name.textContent = getName(extension);
        risk.textContent = riskLevel;
        risk.classList.add(riskLevel);
        meta.textContent = `${extension.Id} - v${extension.Version} - Manifest V${extension.ManifestVersion}`;
        finding.textContent = buildFindingSentence(extension);
        footnotes.textContent = `${permissionCount} ${plural(permissionCount, "permission")} - ${hostPatternCount} ${plural(hostPatternCount, "host pattern")} - ${entryPointCount} ${plural(entryPointCount, "surface")}`;

        if (extension.Id === state.selectedId) {
            card.classList.add("is-active");
        }

        card.addEventListener("click", () => {
            state.selectedId = extension.Id;
            renderWorkflow();
            renderList();
            renderDetail();
        });

        extensionList.appendChild(fragment);
    }
}

function formatArray(items) {
    const normalizedItems = uniqueStrings(items);

    if (normalizedItems.length === 0) {
        return '<span class="muted">None declared</span>';
    }

    return `<div class="chip-list">${normalizedItems.map((item) => `<span class="chip">${escapeHtml(item)}</span>`).join("")}</div>`;
}

function formatEntryFile(file) {
    if (!file) {
        return '<span class="muted">Not declared</span>';
    }

    return `
        <div class="file-item">
            <strong>${escapeHtml(file.RelativePath || "Unnamed file")}</strong>
            <span class="path-text">${escapeHtml(file.FullPath || "")}</span>
            <span class="muted">${file.Exists ? "Exists locally" : "Referenced in the manifest but missing locally"}</span>
        </div>
    `;
}

function formatFileList(files) {
    const normalizedFiles = asArray(files);

    if (normalizedFiles.length === 0) {
        return '<span class="muted">None declared</span>';
    }

    return `<div class="file-list">${normalizedFiles.map((file) => formatEntryFile(file)).join("")}</div>`;
}

function formatContentScripts(contentScripts) {
    const normalizedScripts = asArray(contentScripts);

    if (normalizedScripts.length === 0) {
        return '<span class="muted">No content scripts declared.</span>';
    }

    return `<div class="entry-list">${normalizedScripts.map((item, index) => `
        <div class="entry-item">
            <strong>Content script ${index + 1}</strong>
            <span class="evidence-note">Matches ${escapeHtml(humanList(item.Matches, 4, "no pages"))}${item.RunAt ? ` and runs at ${escapeHtml(item.RunAt)}` : ""}.</span>
            <span class="muted">JavaScript</span>
            ${formatFileList(item.Js)}
            <span class="muted">CSS</span>
            ${formatFileList(item.Css)}
        </div>
    `).join("")}</div>`;
}

function summarizeEntryPoints(extension) {
    const entryPoints = extension.EntryPoints || {};
    const items = [];

    if (entryPoints.Popup) items.push({ label: "Popup", body: formatEntryFile(entryPoints.Popup) });
    if (entryPoints.OptionsPage) items.push({ label: "Options page", body: formatEntryFile(entryPoints.OptionsPage) });
    if (entryPoints.ServiceWorker) items.push({ label: "Service worker", body: formatEntryFile(entryPoints.ServiceWorker) });
    if (entryPoints.BackgroundPage) items.push({ label: "Background page", body: formatEntryFile(entryPoints.BackgroundPage) });
    if (entryPoints.DevToolsPage) items.push({ label: "DevTools page", body: formatEntryFile(entryPoints.DevToolsPage) });
    if (entryPoints.SidePanel) items.push({ label: "Side panel", body: formatEntryFile(entryPoints.SidePanel) });
    if (asArray(entryPoints.BackgroundScripts).length) items.push({ label: "Background scripts", body: formatFileList(entryPoints.BackgroundScripts) });
    if (asArray(entryPoints.SandboxPages).length) items.push({ label: "Sandbox pages", body: formatFileList(entryPoints.SandboxPages) });

    if (asArray(entryPoints.ChromeUrlOverrides).length) {
        items.push({
            label: "Chrome URL overrides",
            body: `<div class="entry-list">${asArray(entryPoints.ChromeUrlOverrides).map((item) => `
                <div class="entry-item">
                    <strong>${escapeHtml(item.Page)}</strong>
                    ${formatEntryFile(item.Resource)}
                </div>
            `).join("")}</div>`,
        });
    }

    items.push({ label: "Content scripts", body: formatContentScripts(entryPoints.ContentScripts) });

    if (asArray(entryPoints.WebAccessibleResources).length) {
        items.push({
            label: "Web-accessible resources",
            body: `<div class="entry-list">${asArray(entryPoints.WebAccessibleResources).map((resource, index) => `
                <div class="entry-item">
                    <strong>Resource group ${index + 1}</strong>
                    <span class="muted">Files</span>
                    ${formatFileList(resource.Resources)}
                    <span class="muted">Matches</span>
                    ${formatArray(resource.Matches)}
                </div>
            `).join("")}</div>`,
        });
    }

    return `<div class="entry-list">${items.map((item) => `
        <div class="entry-item">
            <strong>${escapeHtml(item.label)}</strong>
            ${item.body}
        </div>
    `).join("")}</div>`;
}

function filePreviewMarkup(files) {
    const normalizedFiles = asArray(files);

    if (normalizedFiles.length === 0) {
        return '<span class="muted">No files indexed.</span>';
    }

    const shownFiles = normalizedFiles.slice(0, 120);
    const remainder = normalizedFiles.length - shownFiles.length;

    return `
        <div class="file-list">
            ${shownFiles.map((file) => `
                <div class="file-item">
                    <strong>${escapeHtml(file.RelativePath)}</strong>
                    <span class="muted">${escapeHtml(file.Extension || "(no extension)")} - ${escapeHtml(file.Length)} bytes</span>
                </div>
            `).join("")}
        </div>
        ${remainder > 0 ? `<p class="evidence-note">Showing the first ${shownFiles.length} files; ${remainder} more were indexed.</p>` : ""}
    `;
}

function renderValue(value, fallback = "Unknown") {
    if (value === null || value === undefined || value === "") {
        return fallback;
    }

    return escapeHtml(value);
}

function renderLink(url, label) {
    if (!url) {
        return "Unknown";
    }

    return `<a href="${escapeHtml(url)}" target="_blank" rel="noreferrer">${escapeHtml(label || url)}</a>`;
}

function renderStorePanel(extension) {
    const metadata = extension.StoreMetadata || null;
    const hasLoadedStoreMetadata = Boolean(metadata);
    const storeFetchSucceeded = Boolean(metadata?.FetchSucceeded);

    let statusMarkup = `
        <div class="notice">
            <strong>Store metadata has not been loaded.</strong>
            <p>Local findings are ready. Store details can be fetched for this extension when needed.</p>
            <p><button class="button button-primary" data-store-refresh="${escapeHtml(extension.Id)}" type="button">Load store metadata</button></p>
        </div>
    `;

    if (hasLoadedStoreMetadata && !storeFetchSucceeded) {
        statusMarkup = `
            <div class="notice">
                <strong>Store metadata is unavailable right now.</strong>
                <p>${escapeHtml(metadata.Error || "No additional store information was returned.")}</p>
                <p><button class="button button-primary" data-store-refresh="${escapeHtml(extension.Id)}" type="button">Retry store metadata</button></p>
            </div>
        `;
    }

    if (storeFetchSucceeded) {
        statusMarkup = `
            <div class="notice">
                <strong>Store metadata loaded.</strong>
                <p>Any unknown fields below were not available on the store page.</p>
                <p><button class="button button-primary" data-store-refresh="${escapeHtml(extension.Id)}" type="button">Refresh store metadata</button></p>
            </div>
        `;
    }

    return `
        ${statusMarkup}
        <div class="store-grid">
            <div class="store-item"><strong>Local name</strong><span>${renderValue(extension.Name)}</span></div>
            <div class="store-item"><strong>Local version</strong><span>${renderValue(extension.Version)}</span></div>
            <div class="store-item"><strong>Extension ID</strong><span>${renderValue(extension.Id)}</span></div>
            <div class="store-item"><strong>Store URL</strong><span>${renderLink(extension.WebStoreUrl, "Open Chrome Web Store page")}</span></div>
            <div class="store-item"><strong>Store title</strong><span>${renderValue(metadata?.Title)}</span></div>
            <div class="store-item"><strong>Developer</strong><span>${renderValue(metadata?.Developer)}</span></div>
            <div class="store-item"><strong>Users</strong><span>${renderValue(metadata?.UserCount)}</span></div>
            <div class="store-item"><strong>Rating</strong><span>${metadata?.Rating ? `${escapeHtml(metadata.Rating)} (${renderValue(metadata.RatingsCount, "unknown count")} ratings)` : "Unknown"}</span></div>
            <div class="store-item"><strong>Category</strong><span>${renderValue(metadata?.Category)}</span></div>
            <div class="store-item"><strong>Updated</strong><span>${renderValue(metadata?.Updated)}</span></div>
            <div class="store-item"><strong>Store version</strong><span>${renderValue(metadata?.Version)}</span></div>
            <div class="store-item"><strong>Website</strong><span>${renderLink(metadata?.Website, metadata?.Website)}</span></div>
            <div class="store-item"><strong>Support</strong><span>${renderLink(metadata?.SupportUrl, "Support page")}</span></div>
            <div class="store-item"><strong>Privacy</strong><span>${renderLink(metadata?.PrivacyPolicy, "Privacy policy")}</span></div>
            <div class="store-item"><strong>Local description</strong><span>${renderValue(extension.Description)}</span></div>
        </div>
    `;
}

function renderDetail() {
    const extension = state.extensions.find((item) => item.Id === state.selectedId);

    if (state.phase === "loading") {
        detailPanel.innerHTML = `
            <div class="detail-empty">
                <h2>Scanning</h2>
                <p>The extension evidence will appear here after the scan completes.</p>
            </div>
        `;
        return;
    }

    if (!extension) {
        detailPanel.innerHTML = `
            <div class="detail-empty">
                <h2>No finding selected</h2>
                <p>Choose a result from the list to inspect its manifest, permissions, entry points, and local files.</p>
            </div>
        `;
        return;
    }

    const riskLevel = getRiskLevel(extension);
    const reviewNotes = buildReviewNotes(extension);

    detailPanel.innerHTML = `
        <div class="detail-head">
            <div class="detail-title-block">
                <div class="tags">
                    <span class="tag ${escapeHtml(riskLevel)}">${escapeHtml(riskLevel)} risk</span>
                    <span class="tag">Manifest V${escapeHtml(extension.ManifestVersion)}</span>
                    <span class="tag">Version ${escapeHtml(extension.Version)}</span>
                </div>
                <h2>${escapeHtml(getName(extension))}</h2>
                <p class="detail-meta">${escapeHtml(extension.Description || "No manifest description.")}</p>
            </div>
            <div class="detail-actions">
                <button class="button button-primary" data-action="vscode" type="button">Open in VS Code</button>
                <button class="button" data-action="folder" type="button">Open folder</button>
                <button class="button" data-action="store" type="button">Open store page</button>
            </div>
        </div>

        <section class="natural-summary" aria-label="Natural finding summary">
            <h3>Finding</h3>
            <p>${escapeHtml(buildFindingSentence(extension))}</p>
            <ul class="natural-list">
                ${reviewNotes.map((note) => `<li>${escapeHtml(note)}</li>`).join("")}
            </ul>
        </section>

        <section class="evidence-section">
            <h3>Risk And Permissions</h3>
            <dl class="kv-grid">
                <dt>Risk score</dt>
                <dd>${escapeHtml(extension.Risk?.Score ?? 0)}</dd>
                <dt>Risk reasons</dt>
                <dd>${getRiskReasons(extension).length ? escapeHtml(humanList(getRiskReasons(extension), 6)) : "No obvious high-risk indicators."}</dd>
                <dt>Declared permissions</dt>
                <dd>${formatArray(extension.Permissions?.Permissions)}</dd>
                <dt>Sensitive permissions</dt>
                <dd>${formatArray(extension.Permissions?.HighRiskPermissions)}</dd>
                <dt>Host permissions</dt>
                <dd>${formatArray(extension.Permissions?.HostPermissions)}</dd>
                <dt>Optional permissions</dt>
                <dd>${formatArray(extension.Permissions?.OptionalPermissions)}</dd>
                <dt>Optional host permissions</dt>
                <dd>${formatArray(extension.Permissions?.OptionalHostPermissions)}</dd>
                <dt>Content script matches</dt>
                <dd>${formatArray(extension.Permissions?.ContentScriptMatches)}</dd>
            </dl>
        </section>

        <section class="evidence-section">
            <h3>Entry Points</h3>
            <p class="evidence-note">${escapeHtml(getEntryPointLabels(extension).length ? `The manifest exposes ${humanList(getEntryPointLabels(extension), 6)}.` : "No obvious code entry points were declared.")}</p>
            ${summarizeEntryPoints(extension)}
        </section>

        <section class="evidence-section">
            <h3>Local Paths</h3>
            <div class="file-list">
                <div class="file-item">
                    <strong>Manifest</strong>
                    <span class="code-path">${escapeHtml(extension.ManifestPath)}</span>
                </div>
                <div class="file-item">
                    <strong>Source folder</strong>
                    <span class="code-path">${escapeHtml(extension.FolderPath)}</span>
                </div>
            </div>
        </section>

        <section class="evidence-section">
            <h3>Store Metadata</h3>
            ${renderStorePanel(extension)}
        </section>

        <section class="evidence-section">
            <h3>Indexed Files</h3>
            ${filePreviewMarkup(extension.FileTreePreview)}
        </section>
    `;

    detailPanel.querySelectorAll("[data-action]").forEach((button) => {
        button.addEventListener("click", async () => {
            button.disabled = true;
            try {
                await callAction(extension.Id, button.dataset.action);
            }
            catch (error) {
                alert(error.message);
            }
            finally {
                button.disabled = false;
            }
        });
    });

    detailPanel.querySelectorAll("[data-store-refresh]").forEach((button) => {
        button.addEventListener("click", async () => {
            const originalText = button.textContent;
            button.disabled = true;
            button.textContent = "Loading...";
            try {
                await fetchStoreMetadata(button.dataset.storeRefresh);
            }
            catch (error) {
                alert(error.message);
            }
            finally {
                button.disabled = false;
                button.textContent = originalText;
            }
        });
    });
}

async function fetchStoreMetadata(extensionId) {
    const response = await fetch(`/api/extensions/${extensionId}/store`);
    if (!response.ok) {
        throw new Error(`Store metadata request failed with status ${response.status}.`);
    }

    const storeMetadata = await response.json();
    const index = state.extensions.findIndex((item) => item.Id === extensionId);
    if (index >= 0) {
        state.extensions[index].StoreMetadata = storeMetadata;
        if (state.selectedId === extensionId) {
            renderDetail();
        }
    }
}

async function callAction(extensionId, action) {
    const response = await fetch(`/api/extensions/${extensionId}/open/${action}`, { method: "POST" });
    if (!response.ok) {
        const payload = await response.json().catch(() => ({}));
        throw new Error(payload.error || `Action failed with status ${response.status}.`);
    }
}

async function loadContext() {
    try {
        const response = await fetch("/api/context");
        if (!response.ok) {
            return;
        }

        state.context = await response.json();
    }
    catch {
        state.context = null;
    }
    finally {
        renderWorkflow();
    }
}

async function loadExtensions(refresh = false) {
    state.phase = "loading";
    state.lastError = null;
    refreshButton.disabled = true;
    refreshButton.textContent = refresh ? "Scanning..." : "Loading...";
    renderWorkflow();
    renderFindingsBand();
    renderList();
    renderDetail();

    try {
        const response = await fetch(`/api/extensions${refresh ? "?refresh=true" : ""}`);
        if (!response.ok) {
            throw new Error(`Extension scan failed with status ${response.status}.`);
        }

        const payload = await response.json();
        state.extensions = (Array.isArray(payload) ? payload : [payload]).filter(Boolean).sort(sortByRiskThenName);
        state.phase = "loaded";

        if (!state.extensions.some((item) => item.Id === state.selectedId)) {
            state.selectedId = state.extensions[0]?.Id ?? null;
        }

        applyFilters();
    }
    catch (error) {
        state.phase = "error";
        state.lastError = error.message;
        state.extensions = [];
        state.filtered = [];
        state.selectedId = null;
        renderWorkflow();
        renderFindingsBand();
        renderList();
        renderDetail();
    }
    finally {
        refreshButton.disabled = false;
        refreshButton.textContent = "Run scan";
    }
}

searchInput.addEventListener("input", applyFilters);
riskFilter.addEventListener("change", applyFilters);
manifestFilter.addEventListener("change", applyFilters);
refreshButton.addEventListener("click", () => loadExtensions(true));

loadContext();
loadExtensions(false);
