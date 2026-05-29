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
const manifestFilter = document.getElementById("manifestFilter");
const refreshButton = document.getElementById("refreshButton");
const cardTemplate = document.getElementById("extensionCardTemplate");
const sourceLine = document.getElementById("sourceLine");
const summaryBar = document.getElementById("summaryBar");
const resultsCount = document.getElementById("resultsCount");

const permissionPowerOrder = {
    Critical: 4,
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

function toArray(value) {
    if (Array.isArray(value)) {
        return value.filter((item) => item !== null && item !== undefined);
    }

    if (value === null || value === undefined || value === "") {
        return [];
    }

    return [value];
}

function uniqueStrings(items) {
    const seen = new Set();
    const results = [];

    for (const item of toArray(items)) {
        if (item && typeof item === "object") {
            continue;
        }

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

function getName(extension) {
    return extension?.Name || extension?.Id || "Unnamed extension";
}

function getPermissionItems(extension) {
    return toArray(extension?.Permissions?.PermissionRiskItems)
        .filter((item) => item && item.Name)
        .sort((left, right) => {
            const powerDelta = (permissionPowerOrder[right.Level] || 0) - (permissionPowerOrder[left.Level] || 0);
            if (powerDelta !== 0) {
                return powerDelta;
            }

            return String(left.Name).localeCompare(String(right.Name));
        });
}

function isHostPatternName(value) {
    const text = String(value || "");
    return text === "<all_urls>" || /^[*a-z]+:\/\//i.test(text);
}

function isSitePermissionItem(item) {
    const type = String(item?.Type || "");
    return isHostPatternName(item?.Name) || type.includes("Host permission") || type === "Content script match";
}

function mergePermissionItems(items) {
    const merged = new Map();

    for (const item of items) {
        if (!item?.Name) {
            continue;
        }

        if (!merged.has(item.Name)) {
            merged.set(item.Name, {
                Name: item.Name,
                Level: item.Level || "Low",
                Score: Number(item.Score || 0),
                Description: item.Description || "",
                Types: new Set(),
                Sources: new Set(),
                Optional: false,
                Active: false,
            });
        }

        const target = merged.get(item.Name);
        const itemScore = Number(item.Score || 0);
        if (itemScore > target.Score) {
            target.Score = itemScore;
            target.Level = item.Level || target.Level;
            target.Description = item.Description || target.Description;
        }

        if (item.Type) target.Types.add(item.Type);
        if (item.Source) target.Sources.add(item.Source);
        target.Optional = target.Optional || Boolean(item.Optional);
        target.Active = target.Active || Boolean(item.Active);
    }

    return [...merged.values()].sort((left, right) => {
        const powerDelta = (permissionPowerOrder[right.Level] || 0) - (permissionPowerOrder[left.Level] || 0);
        if (powerDelta !== 0) {
            return powerDelta;
        }

        return left.Name.localeCompare(right.Name);
    });
}

function getApiPermissionItems(extension) {
    return mergePermissionItems(getPermissionItems(extension).filter((item) => !isSitePermissionItem(item)));
}

function getSourceLabel(extension) {
    if (extension?.IsUnpacked) {
        return "Unpacked";
    }

    if (extension?.Source === "Chrome Web Store") {
        return "Web Store";
    }

    return extension?.Source || "Unknown";
}

function getSitePower(pattern, permissionItems) {
    const matches = permissionItems.filter((item) => item.Name === pattern);
    if (matches.length > 0) {
        return matches.reduce((best, item) => Number(item.Score || 0) > Number(best.Score || 0) ? item : best, matches[0]);
    }

    if (String(pattern).match(/<all_urls>|^\*:\/\/\*\/\*|^https?:\/\/\*\/\*/)) {
        return {
            Level: "Critical",
            Score: 5,
            Description: "Can access every or nearly every website.",
        };
    }

    if (String(pattern).match(/^\*:\/\//)) {
        return {
            Level: "High",
            Score: 4,
            Description: "Can access this host across any scheme.",
        };
    }

    if (String(pattern).includes("*")) {
        return {
            Level: "Medium",
            Score: 3,
            Description: "Can access a wildcard set of matching pages.",
        };
    }

    return {
        Level: "Low",
        Score: 1,
        Description: "Limited to a specific host pattern.",
    };
}

function addSitePattern(map, pattern, source, permissionItems) {
    const value = String(pattern || "").trim();
    if (!value) {
        return;
    }

    if (!map.has(value)) {
        const power = getSitePower(value, permissionItems);
        map.set(value, {
            Pattern: value,
            Level: power.Level || "Low",
            Score: Number(power.Score || 0),
            Description: power.Description || "",
            Sources: new Set(),
        });
    }

    map.get(value).Sources.add(source);
}

function getSiteAccessRows(extension) {
    const rows = new Map();
    const permissionItems = getPermissionItems(extension).filter(isSitePermissionItem);
    const permissions = extension.Permissions || {};

    for (const pattern of uniqueStrings(permissions.Permissions).filter(isHostPatternName)) {
        addSitePattern(rows, pattern, "Required host", permissionItems);
    }

    for (const pattern of uniqueStrings(permissions.OptionalPermissions).filter(isHostPatternName)) {
        addSitePattern(rows, pattern, "Optional host", permissionItems);
    }

    for (const pattern of uniqueStrings(permissions.HostPermissions)) {
        addSitePattern(rows, pattern, "Required host", permissionItems);
    }

    for (const pattern of uniqueStrings(permissions.OptionalHostPermissions)) {
        addSitePattern(rows, pattern, "Optional host", permissionItems);
    }

    for (const pattern of uniqueStrings(permissions.ContentScriptMatches)) {
        addSitePattern(rows, pattern, "Content script", permissionItems);
    }

    for (const pattern of uniqueStrings(permissions.ActiveExplicitHosts)) {
        addSitePattern(rows, pattern, "Active explicit", permissionItems);
    }

    for (const pattern of uniqueStrings(permissions.ActiveScriptableHosts)) {
        addSitePattern(rows, pattern, "Active scriptable", permissionItems);
    }

    for (const pattern of uniqueStrings(permissions.GrantedExplicitHosts)) {
        addSitePattern(rows, pattern, "Granted explicit", permissionItems);
    }

    for (const pattern of uniqueStrings(permissions.GrantedScriptableHosts)) {
        addSitePattern(rows, pattern, "Granted scriptable", permissionItems);
    }

    for (const pattern of uniqueStrings(permissions.ExternallyConnectableMatches)) {
        addSitePattern(rows, pattern, "External connect", permissionItems);
    }

    return [...rows.values()].sort((left, right) => {
        const powerDelta = (permissionPowerOrder[right.Level] || 0) - (permissionPowerOrder[left.Level] || 0);
        if (powerDelta !== 0) {
            return powerDelta;
        }

        return left.Pattern.localeCompare(right.Pattern);
    });
}

function getHostPatterns(extension) {
    return uniqueStrings([
        ...toArray(extension?.Permissions?.HostPermissions),
        ...toArray(extension?.Permissions?.OptionalHostPermissions),
        ...toArray(extension?.Permissions?.ContentScriptMatches),
        ...toArray(extension?.Permissions?.ActiveExplicitHosts),
        ...toArray(extension?.Permissions?.ActiveScriptableHosts),
        ...toArray(extension?.Permissions?.GrantedExplicitHosts),
        ...toArray(extension?.Permissions?.GrantedScriptableHosts),
    ]);
}

function getSearchText(extension) {
    return [
        getName(extension),
        extension.Id,
        extension.Description,
        extension.Source,
        extension.Status,
        extension.Author,
        extension.Website,
        extension.UpdateUrl,
        extension.Version,
        extension.ManifestVersion,
        ...uniqueStrings(extension?.Permissions?.Permissions),
        ...uniqueStrings(extension?.Permissions?.OptionalPermissions),
        ...getHostPatterns(extension),
        ...getPermissionItems(extension).flatMap((item) => [item.Name, item.Level, item.Type, item.Source, item.Description]),
    ].join(" ").toLowerCase();
}

function sortByName(left, right) {
    return getName(left).localeCompare(getName(right));
}

function renderValue(value, fallback = "Unknown") {
    if (value === null || value === undefined || value === "") {
        return `<span class="muted">${escapeHtml(fallback)}</span>`;
    }

    return escapeHtml(value);
}

function renderLink(url, label) {
    if (!url) {
        return '<span class="muted">Unknown</span>';
    }

    const safeUrl = escapeHtml(url);
    if (!String(url).match(/^https?:\/\//i)) {
        return `<span class="code-path">${safeUrl}</span>`;
    }

    return `<a href="${safeUrl}" target="_blank" rel="noreferrer">${escapeHtml(label || url)}</a>`;
}

function renderPath(value) {
    if (!value) {
        return '<span class="muted">Unavailable</span>';
    }

    return `<span class="code-path">${escapeHtml(value)}</span>`;
}

function renderSourceLine() {
    const profilePath = state.context?.ChromeProfilePath || "the configured Chrome profile";
    const extensionsPath = state.context?.ChromeExtensionsPath || "extensions folder";

    sourceLine.innerHTML = `
        <span>Profile: ${escapeHtml(profilePath)}</span>
        <span>Extensions: ${escapeHtml(extensionsPath)}</span>
    `;
}

function renderSummaryBar() {
    renderSourceLine();

    if (state.phase === "loading") {
        summaryBar.innerHTML = '<div class="summary-status">Scanning installed extensions...</div>';
        return;
    }

    if (state.phase === "error") {
        summaryBar.innerHTML = `<div class="summary-status error">${escapeHtml(state.lastError || "The scan could not complete.")}</div>`;
        return;
    }

    if (state.phase !== "loaded") {
        summaryBar.innerHTML = "";
        return;
    }

    const total = state.extensions.length;
    const unpacked = state.extensions.filter((item) => item.IsUnpacked).length;
    const webStore = state.extensions.filter((item) => item.Source === "Chrome Web Store").length;
    const enabled = state.extensions.filter((item) => item.Status === "Enabled").length;
    const disabled = state.extensions.filter((item) => item.Status === "Disabled").length;

    summaryBar.innerHTML = `
        <div class="summary-pill"><strong>${total}</strong><span>Total extensions</span></div>
        <div class="summary-pill"><strong>${unpacked}</strong><span>Unpacked/user added</span></div>
        <div class="summary-pill"><strong>${webStore}</strong><span>Web Store</span></div>
        <div class="summary-pill"><strong>${enabled}</strong><span>Enabled</span></div>
        <div class="summary-pill"><strong>${disabled}</strong><span>Disabled</span></div>
    `;
}

function applyFilters() {
    const query = searchInput.value.trim().toLowerCase();
    const manifest = manifestFilter.value;

    state.filtered = state.extensions.filter((extension) => {
        const matchesQuery = !query || getSearchText(extension).includes(query);
        const matchesManifest = manifest === "all" || String(extension.ManifestVersion) === manifest;

        return matchesQuery && matchesManifest;
    }).sort(sortByName);

    if (!state.filtered.some((item) => item.Id === state.selectedId)) {
        state.selectedId = state.filtered[0]?.Id ?? null;
    }

    renderSummaryBar();
    renderList();
    renderDetail();
}

function renderList() {
    extensionList.innerHTML = "";

    if (state.phase === "loading") {
        resultsCount.textContent = "Scan in progress.";
        extensionList.innerHTML = '<div class="notice compact">Results will appear when the scan finishes.</div>';
        return;
    }

    if (state.phase === "error") {
        resultsCount.textContent = "No results available.";
        extensionList.innerHTML = `<div class="notice compact">${escapeHtml(state.lastError || "Scan failed.")}</div>`;
        return;
    }

    resultsCount.textContent = `${state.filtered.length} of ${state.extensions.length} shown`;

    if (state.filtered.length === 0) {
        extensionList.innerHTML = '<div class="notice compact">No extensions match the current filters.</div>';
        return;
    }

    for (const extension of state.filtered) {
        const fragment = cardTemplate.content.cloneNode(true);
        const row = fragment.querySelector(".result-row");
        const name = fragment.querySelector(".extension-name");
        const meta = fragment.querySelector(".extension-meta");
        const id = fragment.querySelector(".extension-id");

        name.textContent = getName(extension);
        meta.textContent = `${getSourceLabel(extension)} | ${extension.Status || "Unknown"} | v${extension.Version || "?"} | MV${extension.ManifestVersion || "?"}`;
        id.textContent = extension.Id;

        if (extension.Id === state.selectedId) {
            row.classList.add("is-active");
        }

        row.addEventListener("click", () => {
            state.selectedId = extension.Id;
            renderList();
            renderDetail();
        });

        extensionList.appendChild(fragment);
    }
}

function infoRow(label, value) {
    return `
        <tr>
            <th>${escapeHtml(label)}</th>
            <td>${value}</td>
        </tr>
    `;
}

function renderInfoTable(extension) {
    const storePage = extension.FromWebStore === true || extension.Source === "Chrome Web Store"
        ? renderLink(extension.WebStoreUrl, "Chrome Web Store page")
        : '<span class="muted">Not a Web Store install</span>';

    return `
        <table class="info-table">
            <tbody>
                ${infoRow("Name", renderValue(getName(extension)))}
                ${infoRow("Extension ID", renderValue(extension.Id))}
                ${infoRow("Status", renderValue(extension.Status))}
                ${infoRow("Source", renderValue(extension.Source))}
                ${infoRow("Version", renderValue(extension.Version))}
                ${infoRow("Manifest", `V${renderValue(extension.ManifestVersion)}`)}
                ${infoRow("Author", renderValue(extension.Author))}
                ${infoRow("Website", renderLink(extension.Website, extension.Website))}
                ${infoRow("Store page", storePage)}
                ${infoRow("Update URL", renderLink(extension.UpdateUrl, extension.UpdateUrl))}
                ${infoRow("Profile", renderPath(extension.ChromeProfilePath))}
                ${infoRow("Source folder", renderPath(extension.FolderPath))}
            </tbody>
        </table>
    `;
}

function renderPermissionPills(items) {
    if (items.length === 0) {
        return '<p class="empty-line">No API permissions declared.</p>';
    }

    return `
        <div class="permission-grid">
            ${items.map((item) => `
                <div class="permission-pill power-${escapeHtml(item.Level || "Low")}">
                    <strong>${escapeHtml(item.Name)}</strong>
                    <span>${escapeHtml(item.Level || "Low")} power</span>
                    <small>${escapeHtml([...item.Types].join(", ") || "Permission")} | ${escapeHtml([...item.Sources].join(", ") || "Manifest")}${item.Optional ? " | optional" : ""}${item.Active ? " | active" : ""}</small>
                    <em>${escapeHtml(item.Description || "")}</em>
                </div>
            `).join("")}
        </div>
    `;
}

function renderPermissions(extension) {
    const items = getApiPermissionItems(extension);

    return `
        <details class="drill-section">
            <summary>
                <span>API Permissions</span>
                <small>${items.length} API permission${items.length === 1 ? "" : "s"}</small>
            </summary>
            ${renderPermissionPills(items)}
        </details>
    `;
}

function renderSiteAccessTable(rows) {
    if (rows.length === 0) {
        return '<p class="empty-line">No host, content script, active, granted, or external site patterns declared.</p>';
    }

    return `
        <div class="site-table-wrap">
            <table class="site-table">
                <thead>
                    <tr>
                        <th>Pattern</th>
                        <th>Power</th>
                        <th>Seen In</th>
                    </tr>
                </thead>
                <tbody>
                    ${rows.map((row) => `
                        <tr>
                            <td><span class="code-path">${escapeHtml(row.Pattern)}</span></td>
                            <td><span class="power-badge power-${escapeHtml(row.Level || "Low")}">${escapeHtml(row.Level || "Low")}</span></td>
                            <td>
                                <div class="source-tags">
                                    ${[...row.Sources].sort().map((source) => `<span>${escapeHtml(source)}</span>`).join("")}
                                </div>
                            </td>
                        </tr>
                    `).join("")}
                </tbody>
            </table>
        </div>
    `;
}

function renderSiteAccess(extension) {
    const rows = getSiteAccessRows(extension);

    return `
        <details class="drill-section">
            <summary>
                <span>Site Access</span>
                <small>${rows.length} unique site pattern${rows.length === 1 ? "" : "s"}</small>
            </summary>
            ${renderSiteAccessTable(rows)}
        </details>
    `;
}

function entryFileLine(file) {
    if (!file) {
        return '<span class="muted">Not declared</span>';
    }

    return `
        <div class="entry-file">
            <span>${escapeHtml(file.RelativePath || "Unnamed file")}</span>
            <small>${file.Exists ? "local" : "missing"}</small>
        </div>
    `;
}

function entryFileList(files) {
    const list = toArray(files);
    if (list.length === 0) {
        return '<span class="muted">None declared</span>';
    }

    return list.map(entryFileLine).join("");
}

function renderContentScripts(contentScripts) {
    const scripts = toArray(contentScripts);
    if (scripts.length === 0) {
        return '<p class="empty-line">No content scripts declared.</p>';
    }

    return scripts.map((script, index) => `
        <div class="entry-card">
            <strong>Content script ${index + 1}</strong>
            <span>Matches: ${escapeHtml(uniqueStrings(script.Matches).join(", ") || "none")}</span>
            <span>Run at: ${escapeHtml(script.RunAt || "default")}</span>
            <small>JavaScript</small>
            ${entryFileList(script.Js)}
            <small>CSS</small>
            ${entryFileList(script.Css)}
        </div>
    `).join("");
}

function renderEntryPoints(extension) {
    const entryPoints = extension.EntryPoints || {};
    const rows = [];

    if (entryPoints.Popup) rows.push(["Popup", entryFileLine(entryPoints.Popup)]);
    if (entryPoints.OptionsPage) rows.push(["Options page", entryFileLine(entryPoints.OptionsPage)]);
    if (entryPoints.ServiceWorker) rows.push(["Service worker", entryFileLine(entryPoints.ServiceWorker)]);
    if (entryPoints.BackgroundPage) rows.push(["Background page", entryFileLine(entryPoints.BackgroundPage)]);
    if (entryPoints.DevToolsPage) rows.push(["DevTools page", entryFileLine(entryPoints.DevToolsPage)]);
    if (entryPoints.SidePanel) rows.push(["Side panel", entryFileLine(entryPoints.SidePanel)]);
    if (toArray(entryPoints.BackgroundScripts).length) rows.push(["Background scripts", entryFileList(entryPoints.BackgroundScripts)]);
    if (toArray(entryPoints.SandboxPages).length) rows.push(["Sandbox pages", entryFileList(entryPoints.SandboxPages)]);

    const rowMarkup = rows.length
        ? rows.map(([label, value]) => `
            <div class="entry-card">
                <strong>${escapeHtml(label)}</strong>
                ${value}
            </div>
        `).join("")
        : '<p class="empty-line">No popup, background, options, DevTools, side panel, or sandbox entry points declared.</p>';

    return `
        <details class="drill-section">
            <summary>
                <span>Entry Points</span>
                <small>${rows.length + toArray(entryPoints.ContentScripts).length} groups</small>
            </summary>
            <div class="entry-list">
                ${rowMarkup}
                ${renderContentScripts(entryPoints.ContentScripts)}
            </div>
        </details>
    `;
}

function insertFileNode(root, file) {
    const parts = String(file.RelativePath || "").split(/[\\/]/).filter(Boolean);
    if (parts.length === 0) {
        return;
    }

    let node = root;
    for (let index = 0; index < parts.length; index += 1) {
        const part = parts[index];
        const isFile = index === parts.length - 1;

        if (isFile) {
            node.files.push({ ...file, name: part });
            continue;
        }

        if (!node.folders.has(part)) {
            node.folders.set(part, { folders: new Map(), files: [] });
        }
        node = node.folders.get(part);
    }
}

function buildFileTree(files) {
    const root = { folders: new Map(), files: [] };
    for (const file of toArray(files)) {
        insertFileNode(root, file);
    }
    return root;
}

function renderFileNode(node, depth = 0) {
    const folders = [...node.folders.entries()].sort(([left], [right]) => left.localeCompare(right));
    const files = [...node.files].sort((left, right) => String(left.name).localeCompare(String(right.name)));

    return `
        <div class="file-tree-level" style="--depth: ${depth}">
            ${folders.map(([name, child]) => `
                <details class="file-folder">
                    <summary>${escapeHtml(name)}</summary>
                    ${renderFileNode(child, depth + 1)}
                </details>
            `).join("")}
            ${files.map((file) => `
                <button class="file-node" type="button" data-file-open="${escapeHtml(file.RelativePath)}">
                    <span>${escapeHtml(file.name)}</span>
                    <small>${escapeHtml(file.Extension || "file")} | ${Number(file.Length || 0).toLocaleString()} bytes</small>
                </button>
            `).join("")}
        </div>
    `;
}

function renderFileTree(extension) {
    const files = toArray(extension.FileTreePreview);
    if (files.length === 0) {
        return `
            <details class="drill-section">
                <summary><span>Indexed Files</span><small>0 files</small></summary>
                <p class="empty-line">No files were indexed for this extension.</p>
            </details>
        `;
    }

    const tree = buildFileTree(files);
    return `
        <details class="drill-section">
            <summary>
                <span>Indexed Files</span>
                <small>${files.length} indexed file${files.length === 1 ? "" : "s"}</small>
            </summary>
            <p class="section-note">Click a file to reveal it in File Explorer.</p>
            <div class="file-tree">${renderFileNode(tree)}</div>
        </details>
    `;
}

function renderDetail() {
    const extension = state.extensions.find((item) => item.Id === state.selectedId);

    if (state.phase === "loading") {
        detailPanel.innerHTML = `
            <div class="detail-empty">
                <h2>Scanning</h2>
                <p>Extension details will appear after the scan completes.</p>
            </div>
        `;
        return;
    }

    if (!extension) {
        detailPanel.innerHTML = `
            <div class="detail-empty">
                <h2>No extension selected</h2>
                <p>Choose an extension from the list to inspect details.</p>
            </div>
        `;
        return;
    }

    const hasLocalSource = Boolean(extension.FolderPath);
    const hasStorePage = extension.FromWebStore === true || extension.Source === "Chrome Web Store";

    detailPanel.innerHTML = `
        <div class="detail-head">
            <div class="detail-title-block">
                <h2>${escapeHtml(getName(extension))}</h2>
                <p class="detail-meta">${escapeHtml(extension.Description || "No manifest description.")}</p>
            </div>
            <div class="detail-actions">
                ${hasLocalSource ? '<button class="button button-primary" data-action="vscode" type="button">Open in VS Code</button>' : ""}
                ${hasLocalSource ? '<button class="button" data-action="folder" type="button">Open folder</button>' : ""}
                ${hasStorePage ? '<button class="button" data-action="store" type="button">Open store page</button>' : ""}
            </div>
        </div>

        ${renderInfoTable(extension)}

        <div class="drill-stack">
            ${renderPermissions(extension)}
            ${renderSiteAccess(extension)}
            ${renderEntryPoints(extension)}
            ${renderFileTree(extension)}
        </div>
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

    detailPanel.querySelectorAll("[data-file-open]").forEach((button) => {
        button.addEventListener("click", async () => {
            button.disabled = true;
            try {
                await openFile(extension.Id, button.dataset.fileOpen);
            }
            catch (error) {
                alert(error.message);
            }
            finally {
                button.disabled = false;
            }
        });
    });
}

async function callAction(extensionId, action) {
    const response = await fetch(`/api/extensions/${extensionId}/open/${action}`, { method: "POST" });
    if (!response.ok) {
        const payload = await response.json().catch(() => ({}));
        throw new Error(payload.error || `Action failed with status ${response.status}.`);
    }
}

async function openFile(extensionId, relativePath) {
    const response = await fetch(`/api/extensions/${extensionId}/open/file`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ relativePath }),
    });

    if (!response.ok) {
        const payload = await response.json().catch(() => ({}));
        throw new Error(payload.error || `File open failed with status ${response.status}.`);
    }
}

async function loadContext() {
    try {
        const response = await fetch("/api/context");
        if (response.ok) {
            state.context = await response.json();
        }
    }
    catch {
        state.context = null;
    }
    finally {
        renderSummaryBar();
    }
}

async function loadExtensions(refresh = false) {
    state.phase = "loading";
    state.lastError = null;
    refreshButton.disabled = true;
    refreshButton.textContent = refresh ? "Scanning..." : "Loading...";
    renderSummaryBar();
    renderList();
    renderDetail();

    try {
        const response = await fetch(`/api/extensions${refresh ? "?refresh=true" : ""}`);
        if (!response.ok) {
            throw new Error(`Extension scan failed with status ${response.status}.`);
        }

        const payload = await response.json();
        state.extensions = toArray(payload).filter(Boolean).sort(sortByName);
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
        renderSummaryBar();
        renderList();
        renderDetail();
    }
    finally {
        refreshButton.disabled = false;
        refreshButton.textContent = "Run scan";
    }
}

searchInput.addEventListener("input", applyFilters);
manifestFilter.addEventListener("change", applyFilters);
refreshButton.addEventListener("click", () => loadExtensions(true));

loadContext();
loadExtensions(false);
