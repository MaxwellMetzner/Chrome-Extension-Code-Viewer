const state = {
    extensions: [],
    filtered: [],
    selectedId: null,
};

const extensionList = document.getElementById("extensionList");
const detailPanel = document.getElementById("detailPanel");
const searchInput = document.getElementById("searchInput");
const riskFilter = document.getElementById("riskFilter");
const manifestFilter = document.getElementById("manifestFilter");
const statsRow = document.getElementById("statsRow");
const refreshButton = document.getElementById("refreshButton");
const cardTemplate = document.getElementById("extensionCardTemplate");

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

function formatArray(items) {
    const normalizedItems = asArray(items).filter((item) => typeof item === "string" || typeof item === "number" || typeof item === "boolean");

    if (normalizedItems.length === 0) {
        return '<span class="muted">None</span>';
    }

    return `<div class="tags">${normalizedItems.map((item) => `<span class="tag">${escapeHtml(item)}</span>`).join("")}</div>`;
}

function formatEntryFile(file) {
    if (!file) {
        return '<span class="muted">Not declared</span>';
    }

    return `
        <div class="file-item">
            <strong>${escapeHtml(file.RelativePath)}</strong>
            <div class="code-path">${escapeHtml(file.FullPath)}</div>
            <div class="muted">${file.Exists ? "Exists locally" : "Referenced but missing locally"}</div>
        </div>
    `;
}

function formatFileList(files) {
    const normalizedFiles = asArray(files);

    if (normalizedFiles.length === 0) {
        return '<span class="muted">None</span>';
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
            <strong>Content Script ${index + 1}</strong>
            <div class="muted">Matches</div>
            ${formatArray(item.Matches)}
            <div class="muted">JavaScript</div>
            ${formatFileList(item.Js)}
            <div class="muted">CSS</div>
            ${formatFileList(item.Css)}
        </div>
    `).join("")}</div>`;
}

function summarizeEntryPoints(extension) {
    const items = [];
    const entryPoints = extension.EntryPoints;

    if (entryPoints.Popup) items.push({ label: "Popup", body: formatEntryFile(entryPoints.Popup) });
    if (entryPoints.OptionsPage) items.push({ label: "Options Page", body: formatEntryFile(entryPoints.OptionsPage) });
    if (entryPoints.ServiceWorker) items.push({ label: "Service Worker", body: formatEntryFile(entryPoints.ServiceWorker) });
    if (entryPoints.BackgroundPage) items.push({ label: "Background Page", body: formatEntryFile(entryPoints.BackgroundPage) });
    if (entryPoints.DevToolsPage) items.push({ label: "DevTools Page", body: formatEntryFile(entryPoints.DevToolsPage) });
    if (entryPoints.SidePanel) items.push({ label: "Side Panel", body: formatEntryFile(entryPoints.SidePanel) });
    if (entryPoints.BackgroundScripts?.length) items.push({ label: "Background Scripts", body: formatFileList(entryPoints.BackgroundScripts) });
    if (entryPoints.SandboxPages?.length) items.push({ label: "Sandbox Pages", body: formatFileList(entryPoints.SandboxPages) });
    if (entryPoints.ChromeUrlOverrides?.length) {
        items.push({
            label: "Chrome URL Overrides",
            body: `<div class="entry-list">${entryPoints.ChromeUrlOverrides.map((item) => `
                <div class="entry-item">
                    <strong>${escapeHtml(item.Page)}</strong>
                    ${formatEntryFile(item.Resource)}
                </div>
            `).join("")}</div>`
        });
    }

    items.push({ label: "Content Scripts", body: formatContentScripts(entryPoints.ContentScripts) });

    if (entryPoints.WebAccessibleResources?.length) {
        items.push({
            label: "Web Accessible Resources",
            body: `<div class="entry-list">${entryPoints.WebAccessibleResources.map((resource, index) => `
                <div class="entry-item">
                    <strong>Resource Group ${index + 1}</strong>
                    ${formatFileList(resource.Resources)}
                    <div class="muted">Matches</div>
                    ${formatArray(resource.Matches)}
                </div>
            `).join("")}</div>`
        });
    }

    return `<div class="entry-list">${items.map((item) => `
        <div class="entry-item">
            <strong>${escapeHtml(item.label)}</strong>
            ${item.body}
        </div>
    `).join("")}</div>`;
}

function renderStats() {
    const highCount = state.extensions.filter((item) => item.Risk.Level === "High").length;
    const mediumCount = state.extensions.filter((item) => item.Risk.Level === "Medium").length;
    statsRow.innerHTML = [
        `${state.extensions.length} extensions`,
        `${highCount} high risk`,
        `${mediumCount} medium risk`
    ].map((text) => `<span class="stat-pill">${escapeHtml(text)}</span>`).join("");
}

function applyFilters() {
    const query = searchInput.value.trim().toLowerCase();
    const risk = riskFilter.value;
    const manifest = manifestFilter.value;

    state.filtered = state.extensions.filter((extension) => {
        const haystack = [
            extension.Name,
            extension.Id,
            extension.Description,
            ...asArray(extension.Permissions?.Permissions),
            ...asArray(extension.Permissions?.HostPermissions),
            ...asArray(extension.Permissions?.ContentScriptMatches)
        ].join(" ").toLowerCase();

        const matchesQuery = !query || haystack.includes(query);
        const matchesRisk = risk === "all" || extension.Risk.Level === risk;
        const matchesManifest = manifest === "all" || String(extension.ManifestVersion) === manifest;

        return matchesQuery && matchesRisk && matchesManifest;
    });

    if (!state.filtered.some((item) => item.Id === state.selectedId)) {
        state.selectedId = state.filtered[0]?.Id ?? null;
    }

    renderList();
    renderDetail();
}

function renderList() {
    extensionList.innerHTML = "";

    if (state.filtered.length === 0) {
        extensionList.innerHTML = '<div class="notice">No extensions match the current filters.</div>';
        return;
    }

    for (const extension of state.filtered) {
        const fragment = cardTemplate.content.cloneNode(true);
        const card = fragment.querySelector(".extension-card");
        const name = fragment.querySelector(".extension-name");
        const risk = fragment.querySelector(".risk-pill");
        const meta = fragment.querySelector(".extension-meta");
        const subline = fragment.querySelector(".extension-subline");

        name.textContent = extension.Name || extension.Id;
        risk.textContent = extension.Risk.Level;
        risk.classList.add(extension.Risk.Level);
        meta.textContent = `${extension.Id} • v${extension.Version} • MV${extension.ManifestVersion}`;
        subline.textContent = extension.Description || "No manifest description.";

        if (extension.Id === state.selectedId) {
            card.classList.add("is-active");
        }

        card.addEventListener("click", () => {
            state.selectedId = extension.Id;
            renderList();
            renderDetail();
        });

        extensionList.appendChild(fragment);
    }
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

function filePreviewMarkup(files) {
    const normalizedFiles = asArray(files);

    if (normalizedFiles.length === 0) {
        return '<span class="muted">No files indexed.</span>';
    }

    return `<div class="file-list">${normalizedFiles.slice(0, 120).map((file) => `
        <div class="file-item">
            <strong>${escapeHtml(file.RelativePath)}</strong>
            <div class="muted">${escapeHtml(file.Extension || "(no extension)")} • ${file.Length} bytes</div>
        </div>
    `).join("")}</div>`;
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
            <p>Store metadata has not been loaded yet. Local extension information is shown below.</p>
            <button class="button button-primary" data-store-refresh="${escapeHtml(extension.Id)}">Load store metadata</button>
        </div>
    `;

    if (hasLoadedStoreMetadata && !storeFetchSucceeded) {
        statusMarkup = `
            <div class="notice">
                <p>Store metadata is unavailable for this extension right now. The extension is still listed because it exists locally.</p>
                <p>${escapeHtml(metadata.Error || "No additional store information was returned.")}</p>
                <button class="button button-primary" data-store-refresh="${escapeHtml(extension.Id)}">Retry</button>
            </div>
        `;
    }

    if (storeFetchSucceeded) {
        statusMarkup = `
            <div class="notice">
                <p>Store metadata loaded successfully. Missing fields below simply were not available on the store page.</p>
                <button class="button button-primary" data-store-refresh="${escapeHtml(extension.Id)}">Refresh store metadata</button>
            </div>
        `;
    }

    return `
        ${statusMarkup}
        <div class="store-grid">
            <div class="store-item"><strong>Local Name</strong><span>${renderValue(extension.Name)}</span></div>
            <div class="store-item"><strong>Local Version</strong><span>${renderValue(extension.Version)}</span></div>
            <div class="store-item"><strong>Extension ID</strong><span>${renderValue(extension.Id)}</span></div>
            <div class="store-item"><strong>Store URL</strong><span>${renderLink(extension.WebStoreUrl, "Open Chrome Web Store page")}</span></div>
            <div class="store-item"><strong>Store Title</strong><span>${renderValue(metadata?.Title)}</span></div>
            <div class="store-item"><strong>Developer</strong><span>${renderValue(metadata?.Developer)}</span></div>
            <div class="store-item"><strong>Users</strong><span>${renderValue(metadata?.UserCount)}</span></div>
            <div class="store-item"><strong>Rating</strong><span>${metadata?.Rating ? `${escapeHtml(metadata.Rating)} (${renderValue(metadata.RatingsCount, "unknown count")} ratings)` : "Unknown"}</span></div>
            <div class="store-item"><strong>Category</strong><span>${renderValue(metadata?.Category)}</span></div>
            <div class="store-item"><strong>Updated</strong><span>${renderValue(metadata?.Updated)}</span></div>
            <div class="store-item"><strong>Store Version</strong><span>${renderValue(metadata?.Version)}</span></div>
            <div class="store-item"><strong>Website</strong><span>${renderLink(metadata?.Website, metadata?.Website)}</span></div>
            <div class="store-item"><strong>Support</strong><span>${renderLink(metadata?.SupportUrl, "Support page")}</span></div>
            <div class="store-item"><strong>Privacy</strong><span>${renderLink(metadata?.PrivacyPolicy, "Privacy policy")}</span></div>
            <div class="store-item"><strong>Local Description</strong><span>${renderValue(extension.Description)}</span></div>
        </div>
    `;
}

function renderDetail() {
    const extension = state.extensions.find((item) => item.Id === state.selectedId);
    if (!extension) {
        detailPanel.innerHTML = `
            <div class="detail-empty">
                <h2>No extension selected</h2>
            </div>
        `;
        return;
    }

    detailPanel.innerHTML = `
        <div class="detail-head">
            <div class="detail-title-block">
                <div class="tags">
                    <span class="tag">${escapeHtml(extension.Id)}</span>
                    <span class="tag">MV${escapeHtml(extension.ManifestVersion)}</span>
                    <span class="tag">Version ${escapeHtml(extension.Version)}</span>
                </div>
                <h2>${escapeHtml(extension.Name || extension.Id)}</h2>
                <p class="detail-meta">${escapeHtml(extension.Description || "No manifest description.")}</p>
            </div>
            <div class="detail-actions">
                <button class="button button-primary" data-action="vscode">Open in VS Code</button>
                <button class="button" data-action="folder">Open folder</button>
                <button class="button" data-action="store">Open store page</button>
            </div>
        </div>

        <div class="detail-grid">
            <section class="panel">
                <h3>Risk Summary</h3>
                <dl class="kv-grid">
                    <dt>Level</dt>
                    <dd>${escapeHtml(extension.Risk.Level)}</dd>
                    <dt>Score</dt>
                    <dd>${escapeHtml(extension.Risk.Score)}</dd>
                    <dt>Reasons</dt>
                    <dd>${extension.Risk.Reasons?.length ? escapeHtml(extension.Risk.Reasons.join(", ")) : "No obvious high-risk indicators."}</dd>
                </dl>
            </section>

            <section class="panel">
                <h3>Local Paths</h3>
                <div class="file-item">
                    <strong>Manifest</strong>
                    <div class="code-path">${escapeHtml(extension.ManifestPath)}</div>
                </div>
                <div class="file-item">
                    <strong>Source Folder</strong>
                    <div class="code-path">${escapeHtml(extension.FolderPath)}</div>
                </div>
            </section>

            <section class="panel panel-wide">
                <h3>Permissions and Host Access</h3>
                <div class="entry-list">
                    <div class="entry-item"><strong>Permissions</strong>${formatArray(extension.Permissions.Permissions)}</div>
                    <div class="entry-item"><strong>High-Risk Permissions</strong>${formatArray(extension.Permissions.HighRiskPermissions)}</div>
                    <div class="entry-item"><strong>Host Permissions</strong>${formatArray(extension.Permissions.HostPermissions)}</div>
                    <div class="entry-item"><strong>Optional Permissions</strong>${formatArray(extension.Permissions.OptionalPermissions)}</div>
                    <div class="entry-item"><strong>Optional Host Permissions</strong>${formatArray(extension.Permissions.OptionalHostPermissions)}</div>
                    <div class="entry-item"><strong>Content Script Matches</strong>${formatArray(extension.Permissions.ContentScriptMatches)}</div>
                </div>
            </section>

            <section class="panel panel-wide">
                <h3>Entry Points</h3>
                ${summarizeEntryPoints(extension)}
            </section>

            <section class="panel panel-wide">
                <h3>Store Metadata</h3>
                ${renderStorePanel(extension)}
            </section>

            <section class="panel panel-wide">
                <h3>Indexed Files</h3>
                ${filePreviewMarkup(extension.FileTreePreview)}
            </section>
        </div>
    `;

    detailPanel.querySelectorAll("[data-action]").forEach((button) => {
        button.addEventListener("click", async () => {
            button.disabled = true;
            try {
                await callAction(extension.Id, button.dataset.action);
            } catch (error) {
                alert(error.message);
            } finally {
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
            } catch (error) {
                alert(error.message);
            } finally {
                button.disabled = false;
                button.textContent = originalText;
            }
        });
    });
}

async function loadExtensions(refresh = false) {
    refreshButton.disabled = true;
    refreshButton.textContent = refresh ? "Refreshing..." : "Loading...";

    try {
        const response = await fetch(`/api/extensions${refresh ? "?refresh=true" : ""}`);
        if (!response.ok) {
            throw new Error(`Extension scan failed with status ${response.status}.`);
        }

        state.extensions = await response.json();
        state.extensions.sort((left, right) => (left.Name || left.Id).localeCompare(right.Name || right.Id));
        renderStats();
        applyFilters();
    } catch (error) {
        detailPanel.innerHTML = `<div class="notice">${escapeHtml(error.message)}</div>`;
    } finally {
        refreshButton.disabled = false;
        refreshButton.textContent = "Refresh scan";
    }
}

searchInput.addEventListener("input", applyFilters);
riskFilter.addEventListener("change", applyFilters);
manifestFilter.addEventListener("change", applyFilters);
refreshButton.addEventListener("click", () => loadExtensions(true));

loadExtensions(false);