import Foundation

enum WebDAVBrowserUI {
    static func directoryPage(directoryURL: URL, root: URL) -> String {
        let fm = FileManager.default
        let baseHref = WebDAVPath.href(for: directoryURL, root: root, isDirectory: true)
        let audioExtensions: Set<String> = ["mp3", "m4a", "m4b", "aac", "adts", "wav", "wave", "aif", "aiff", "aifc", "flac", "caf"]
        let children = (try? fm.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        let sorted = children.sorted { lhs, rhs in
            var lhsDir: ObjCBool = false
            var rhsDir: ObjCBool = false
            fm.fileExists(atPath: lhs.path, isDirectory: &lhsDir)
            fm.fileExists(atPath: rhs.path, isDirectory: &rhsDir)
            if lhsDir.boolValue != rhsDir.boolValue {
                return lhsDir.boolValue
            }
            return lhs.lastPathComponent.localizedCaseInsensitiveCompare(rhs.lastPathComponent) == .orderedAscending
        }

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short

        var rows = ""
        for child in sorted {
            var isDir: ObjCBool = false
            fm.fileExists(atPath: child.path, isDirectory: &isDir)
            let attributes = (try? fm.attributesOfItem(atPath: child.path)) ?? [:]
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            let modDate = (attributes[.modificationDate] as? Date) ?? Date()
            let name = child.lastPathComponent
            let href = WebDAVPath.href(for: child, root: root, isDirectory: isDir.boolValue)
            let isAudio = !isDir.boolValue && audioExtensions.contains(child.pathExtension.lowercased())
            let kind = isDir.boolValue ? "folder" : (isAudio ? "audio" : "file")
            let sizeText = isDir.boolValue ? "—" : ByteCountFormatter.string(fromByteCount: size, countStyle: .file)

            let leadingVisual: String
            if isDir.boolValue {
                leadingVisual = """
                <span class="folder-icon" aria-hidden="true">
                    <svg viewBox="0 0 24 24"><path d="M3.5 7.2A2.2 2.2 0 0 1 5.7 5h4c.6 0 1.2.3 1.6.7l1.1 1.1h6A2.2 2.2 0 0 1 20.5 9v7.8a2.2 2.2 0 0 1-2.2 2.2h-12a2.2 2.2 0 0 1-2.2-2.2V7.2Z"/></svg>
                </span>
                """
            } else if isAudio {
                let artworkSrc = "/__stash-artwork\(href)"
                leadingVisual = """
                <span class="cover-frame">
                    <img class="cover" src="\(escapeAttribute(artworkSrc))" loading="lazy" decoding="async" width="40" height="40" alt="" onerror="this.parentElement.remove()">
                </span>
                """
            } else {
                leadingVisual = ""
            }

            let downloadButton = (isDir.boolValue || isAudio) ? "" : """
                <a class="action-btn" href="\(escapeAttribute(href))" download title="Download" aria-label="Download \(escapeAttribute(name))">
                    <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3v11m0 0 4-4m-4 4-4-4M5 19h14"/></svg>
                </a>
            """

            let nameLink: String
            if isDir.boolValue {
                nameLink = """
                <a class="item-link" href="\(escapeAttribute(href))">
                    \(leadingVisual)
                    <span class="item-name">\(escapeHTML(name))</span>
                </a>
                """
            } else if isAudio {
                nameLink = """
                <span class="item-static">
                    \(leadingVisual)
                    <span class="item-name">\(escapeHTML(name))</span>
                </span>
                """
            } else {
                nameLink = """
                <a class="item-link" href="\(escapeAttribute(href))" download>
                    \(leadingVisual)
                    <span class="item-name">\(escapeHTML(name))</span>
                </a>
                """
            }

            rows += """
            <tr data-name="\(escapeAttribute(name))" data-href="\(escapeAttribute(href))" data-kind="\(kind)">
                <td class="name-cell">
                    \(nameLink)
                </td>
                <td class="size-cell">\(escapeHTML(sizeText))</td>
                <td class="date-cell">\(escapeHTML(dateFormatter.string(from: modDate)))</td>
                <td class="actions-cell">
                    \(downloadButton)
                    <button class="action-btn" type="button" data-action="rename" title="Rename" aria-label="Rename \(escapeAttribute(name))">
                        <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 20h4l10.5-10.5a2.1 2.1 0 0 0-3-3L5 17v3Zm11.5-12 2.5 2.5"/></svg>
                    </button>
                    <button class="action-btn danger" type="button" data-action="delete" title="Delete" aria-label="Delete \(escapeAttribute(name))">
                        <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 7h14M9 7V4h6v3m-8 0 1 13h8l1-13M10 11v5m4-5v5"/></svg>
                    </button>
                </td>
            </tr>
            """
        }

        let contentHTML: String
        if rows.isEmpty {
            contentHTML = """
            <div class="empty-state">
                <h2>This folder is empty</h2>
                <p>Upload songs or create a folder to get started.</p>
            </div>
            """
        } else {
            contentHTML = """
            <table>
                <thead>
                    <tr>
                        <th>Name</th>
                        <th>Size</th>
                        <th>Modified</th>
                        <th></th>
                    </tr>
                </thead>
                <tbody>
                    \(rows)
                </tbody>
            </table>
            """
        }

        let breadcrumbs = breadcrumbHTML(directoryURL: directoryURL, root: root)
        let logoTag: String
        if let data = LocalWebDAVServer.logoPNGData {
            logoTag = "<img class=\"brand-logo\" src=\"data:image/png;base64,\(data.base64EncodedString())\" alt=\"Stash\">"
        } else {
            logoTag = "<span class=\"brand-wordmark\">STASH</span>"
        }

        return #"""
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <title>Stash Transfer</title>
        <style>
        :root {
            color-scheme: dark;
            --bg: #070707;
            --surface: #111111;
            --surface-2: #1A1A1A;
            --surface-3: #242424;
            --border: rgba(255,255,255,.10);
            --text: #FAFAFA;
            --muted: #A3A3A3;
            --faint: #737373;
            --accent: #FFFFFF;
            --accent-soft: rgba(255,255,255,.09);
            --danger: #FFFFFF;
            --danger-soft: rgba(255,255,255,.13);
        }
        * { box-sizing: border-box; }
        html, body { min-height: 100%; margin: 0; }
        body {
            background: radial-gradient(900px 460px at 50% -220px, #1B1B1B 0%, var(--bg) 70%);
            color: var(--text);
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "Segoe UI", sans-serif;
            -webkit-font-smoothing: antialiased;
        }
        button, input { font: inherit; }
        .page { width: min(1080px, calc(100% - 32px)); margin: 0 auto; padding: 28px 0 90px; }
        .topbar { display: flex; align-items: center; justify-content: space-between; gap: 16px; padding: 10px 2px 22px; }
        .brand { display: flex; align-items: center; gap: 14px; min-width: 0; }
        .brand-logo { height: 24px; width: auto; display: block; }
        .brand-wordmark { font-size: 22px; font-weight: 800; letter-spacing: .08em; }
        .brand-divider { width: 1px; height: 24px; background: var(--border); }
        .brand-page { color: var(--muted); font-size: 15px; font-weight: 500; white-space: nowrap; }
        .pill { display: inline-flex; align-items: center; gap: 7px; color: var(--muted); font-size: 12px; font-weight: 600; border: 1px solid var(--border); background: rgba(255,255,255,.04); border-radius: 999px; padding: 7px 12px; white-space: nowrap; }
        .pill-dot { width: 7px; height: 7px; border-radius: 50%; background: var(--text); box-shadow: 0 0 10px rgba(255,255,255,.35); }
        .card { background: rgba(17,17,17,.90); border: 1px solid var(--border); border-radius: 22px; box-shadow: 0 24px 70px rgba(0,0,0,.35); backdrop-filter: blur(22px); -webkit-backdrop-filter: blur(22px); overflow: hidden; }
        .toolbar { display: flex; align-items: center; justify-content: space-between; gap: 14px; padding: 16px 18px; border-bottom: 1px solid var(--border); flex-wrap: wrap; }
        .crumbs { display: flex; align-items: center; gap: 4px; flex-wrap: wrap; min-width: 0; }
        .crumb { color: var(--muted); text-decoration: none; font-size: 14px; font-weight: 600; padding: 6px 9px; border-radius: 9px; transition: background .15s, color .15s; }
        .crumb:hover { color: var(--text); background: rgba(255,255,255,.07); }
        .crumb.current { color: var(--text); background: rgba(255,255,255,.09); }
        .crumb-sep { color: var(--faint); font-size: 12px; user-select: none; }
        .toolbar-actions { display: flex; align-items: center; gap: 9px; flex-wrap: wrap; }
        .btn { appearance: none; border: 1px solid var(--border); background: rgba(255,255,255,.075); color: var(--text); border-radius: 999px; padding: 9px 14px; font-size: 13px; font-weight: 650; display: inline-flex; align-items: center; gap: 7px; cursor: pointer; transition: transform .12s, background .15s, border-color .15s; }
        .btn:hover { background: rgba(255,255,255,.13); border-color: rgba(255,255,255,.16); }
        .btn:active { transform: scale(.97); }
        .btn.primary { background: var(--accent); border-color: transparent; color: #000000; }
        .btn.primary:hover { background: #D4D4D4; }
        .btn svg { width: 15px; height: 15px; fill: none; stroke: currentColor; stroke-width: 2; stroke-linecap: round; stroke-linejoin: round; }
        .drop-hint { padding: 0 18px; max-height: 0; overflow: hidden; color: var(--accent); font-size: 12.5px; font-weight: 600; transition: max-height .2s, padding .2s; text-align: center; background: var(--accent-soft); }
        .drop-hint.active { max-height: 46px; padding: 13px 18px; border-bottom: 1px solid rgba(255,255,255,.16); }
        .table-wrap { overflow-x: auto; }
        table { width: 100%; border-collapse: collapse; }
        thead th { text-align: left; color: var(--faint); font-size: 11px; font-weight: 700; letter-spacing: .08em; text-transform: uppercase; padding: 12px 16px; border-bottom: 1px solid var(--border); white-space: nowrap; }
        tbody tr { border-bottom: 1px solid rgba(255,255,255,.055); transition: background .15s; }
        tbody tr:last-child { border-bottom: 0; }
        tbody tr:hover { background: rgba(255,255,255,.035); }
        td { padding: 11px 16px; vertical-align: middle; }
        .name-cell { min-width: 240px; }
        .item-link, .item-static { display: inline-flex; align-items: center; gap: 11px; color: var(--text); text-decoration: none; min-width: 0; max-width: 100%; }
        .item-link:hover .item-name { text-decoration: underline; text-decoration-color: rgba(255,255,255,.35); text-underline-offset: 3px; }
        .folder-icon { width: 17px; height: 17px; flex: none; display: inline-flex; align-items: center; justify-content: center; color: var(--muted); }
        .folder-icon svg { width: 17px; height: 17px; fill: none; stroke: currentColor; stroke-width: 1.7; stroke-linecap: round; stroke-linejoin: round; }
        .cover-frame { width: 40px; height: 40px; border-radius: 8px; overflow: hidden; flex: none; background: var(--surface-2); border: 1px solid var(--border); }
        .cover { width: 100%; height: 100%; object-fit: cover; display: block; }
        .item-name { font-size: 14.5px; font-weight: 600; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
        .size-cell, .date-cell { color: var(--muted); font-size: 12.5px; white-space: nowrap; }
        .actions-cell { text-align: right; white-space: nowrap; }
        .action-btn { display: inline-flex; align-items: center; justify-content: center; width: 32px; height: 32px; border-radius: 9px; border: 0; background: transparent; color: var(--muted); cursor: pointer; text-decoration: none; vertical-align: middle; margin-left: 2px; transition: background .15s, color .15s; }
        .action-btn:hover { background: rgba(255,255,255,.09); color: var(--text); }
        .action-btn.danger:hover { background: var(--danger-soft); color: var(--danger); }
        .action-btn svg { width: 16px; height: 16px; fill: none; stroke: currentColor; stroke-width: 2; stroke-linecap: round; stroke-linejoin: round; }
        .empty-state { padding: 70px 24px; text-align: center; color: var(--muted); }
        .empty-state h2 { margin: 0; font-size: 18px; color: var(--text); }
        .empty-state p { margin: 6px 0 0; font-size: 13px; }
        .footer-note { color: var(--faint); font-size: 12px; text-align: center; padding: 18px 12px 0; }
        .upload-panel { position: fixed; right: 18px; bottom: 18px; width: min(380px, calc(100% - 36px)); background: rgba(17,17,17,.96); border: 1px solid var(--border); border-radius: 18px; box-shadow: 0 20px 60px rgba(0,0,0,.55); backdrop-filter: blur(22px); -webkit-backdrop-filter: blur(22px); overflow: hidden; z-index: 10; }
        .upload-panel.hidden { display: none; }
        .upload-header { padding: 12px 15px; display: flex; align-items: center; justify-content: space-between; gap: 12px; font-size: 13px; font-weight: 700; border-bottom: 1px solid var(--border); }
        .upload-close { background: transparent; border: 0; color: var(--muted); cursor: pointer; font-size: 16px; line-height: 1; padding: 4px; }
        .upload-list { max-height: 240px; overflow: auto; padding: 6px 0; }
        .upload-item { padding: 9px 15px; }
        .upload-top { display: flex; justify-content: space-between; gap: 10px; font-size: 12.5px; margin-bottom: 6px; }
        .upload-name { font-weight: 600; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
        .upload-status { color: var(--muted); white-space: nowrap; }
        .upload-status.done { color: var(--accent); }
        .upload-status.error { color: var(--danger); }
        .track { height: 6px; border-radius: 999px; background: rgba(255,255,255,.10); overflow: hidden; }
        .track-fill { height: 100%; width: 0%; border-radius: inherit; background: var(--accent); transition: width .15s linear; }
        .upload-meta { color: var(--faint); font-size: 11px; margin-top: 5px; }
        @media (max-width: 640px) {
            .page { width: calc(100% - 20px); padding-top: 16px; }
            .topbar { padding-bottom: 14px; }
            .brand-page, .pill { display: none; }
            thead { display: none; }
            table, tbody, tr, td { display: block; width: 100%; }
            tbody tr { padding: 8px 6px; }
            td { padding: 4px 10px; }
            .size-cell, .date-cell { display: inline-block; width: auto; }
            .size-cell { margin-left: 0; }
            .date-cell { margin-left: 10px; }
            .actions-cell { text-align: left; padding-left: 10px; }
            .name-cell { min-width: 0; }
            .item-name { max-width: calc(100vw - 120px); }
        }
        </style>
        </head>
        <body data-base="\#(escapeAttribute(baseHref))">
        <div class="page">
            <header class="topbar">
                <div class="brand">
                    \#(logoTag)
                    <span class="brand-divider"></span>
                    <span class="brand-page">Transfer</span>
                </div>
                <div class="pill"><span class="pill-dot"></span>Local WebDAV</div>
            </header>

            <main class="card">
                <div class="toolbar">
                    <nav class="crumbs" aria-label="Folder path">
                        \#(breadcrumbs)
                    </nav>
                    <div class="toolbar-actions">
                        <button class="btn" type="button" id="newFolderBtn">
                            <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg>
                            New Folder
                        </button>
                        <button class="btn primary" type="button" id="uploadBtn">
                            <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 16V4m0 0L8 8m4-4 4 4M5 20h14"/></svg>
                            Upload Files
                        </button>
                        <input id="fileInput" type="file" multiple hidden>
                    </div>
                </div>
                <div class="drop-hint" id="dropHint">Drop files to upload to this folder</div>
                <div class="table-wrap">
                    \#(contentHTML)
                </div>
            </main>

            <p class="footer-note">Files are stored directly in your Stash folder. Uploaded music appears in the app automatically.</p>
        </div>

        <div class="upload-panel hidden" id="uploadPanel">
            <div class="upload-header">
                <span>Uploads</span>
                <button class="upload-close" type="button" id="uploadClose" aria-label="Dismiss uploads">×</button>
            </div>
            <div class="upload-list" id="uploadList"></div>
        </div>

        <script>
        (function () {
            const basePath = document.body.dataset.base || "/";
            const uploadPanel = document.getElementById("uploadPanel");
            const uploadList = document.getElementById("uploadList");
            const uploadClose = document.getElementById("uploadClose");
            const fileInput = document.getElementById("fileInput");
            const uploadBtn = document.getElementById("uploadBtn");
            const newFolderBtn = document.getElementById("newFolderBtn");
            const dropHint = document.getElementById("dropHint");

            function encodedName(name) {
                return encodeURIComponent(name);
            }

            function reloadSoon() {
                setTimeout(() => window.location.reload(), 550);
            }

            async function davRequest(method, url, headers) {
                const response = await fetch(url, {
                    method,
                    headers: headers || {},
                    credentials: "same-origin"
                });
                if (!response.ok) {
                    throw new Error("Server returned " + response.status);
                }
                return response;
            }

            newFolderBtn.addEventListener("click", async () => {
                const name = window.prompt("New folder name");
                if (!name) return;
                const trimmed = name.trim();
                if (!trimmed || trimmed.includes("/") || trimmed.includes("\\")) {
                    window.alert("Folder name cannot be empty or contain slashes.");
                    return;
                }
                try {
                    await davRequest("MKCOL", basePath + encodedName(trimmed));
                    window.location.reload();
                } catch (error) {
                    window.alert("Could not create folder: " + error.message);
                }
            });

            document.querySelectorAll("[data-action]").forEach((button) => {
                button.addEventListener("click", async (event) => {
                    event.preventDefault();
                    const row = button.closest("tr");
                    if (!row) return;
                    const name = row.dataset.name;
                    const href = row.dataset.href;
                    const action = button.dataset.action;
                    if (action === "delete") {
                        if (!window.confirm("Delete \"" + name + "\" permanently?")) return;
                        try {
                            await davRequest("DELETE", href);
                            window.location.reload();
                        } catch (error) {
                            window.alert("Could not delete: " + error.message);
                        }
                    } else if (action === "rename") {
                        const newName = window.prompt("Rename to", name);
                        if (!newName) return;
                        const trimmed = newName.trim();
                        if (!trimmed || trimmed === name) return;
                        if (trimmed.includes("/") || trimmed.includes("\\")) {
                            window.alert("Name cannot contain slashes.");
                            return;
                        }
                        const destination = new URL(basePath + encodedName(trimmed), window.location.origin).href;
                        try {
                            await davRequest("MOVE", href, {
                                "Destination": destination,
                                "Overwrite": "T"
                            });
                            window.location.reload();
                        } catch (error) {
                            window.alert("Could not rename: " + error.message);
                        }
                    }
                });
            });

            uploadBtn.addEventListener("click", () => fileInput.click());
            uploadClose.addEventListener("click", () => uploadPanel.classList.add("hidden"));

            let activeUploads = 0;
            let failedUploads = 0;

            function formatBytes(bytes) {
                if (!Number.isFinite(bytes) || bytes <= 0) return "0 B";
                const units = ["B", "KB", "MB", "GB"];
                let value = bytes;
                let index = 0;
                while (value >= 1024 && index < units.length - 1) {
                    value /= 1024;
                    index += 1;
                }
                return (index === 0 ? value.toFixed(0) : value.toFixed(1)) + " " + units[index];
            }

            function createUploadItem(file) {
                const item = document.createElement("div");
                item.className = "upload-item";
                const top = document.createElement("div");
                top.className = "upload-top";
                const nameEl = document.createElement("span");
                nameEl.className = "upload-name";
                nameEl.textContent = file.name;
                const statusEl = document.createElement("span");
                statusEl.className = "upload-status";
                statusEl.textContent = "0%";
                top.appendChild(nameEl);
                top.appendChild(statusEl);
                const track = document.createElement("div");
                track.className = "track";
                const fill = document.createElement("div");
                fill.className = "track-fill";
                track.appendChild(fill);
                const meta = document.createElement("div");
                meta.className = "upload-meta";
                meta.textContent = formatBytes(file.size);
                item.appendChild(top);
                item.appendChild(track);
                item.appendChild(meta);
                uploadList.prepend(item);
                return { statusEl, fill, meta };
            }

            function uploadFiles(fileList) {
                const files = Array.from(fileList || []);
                if (!files.length) return;
                uploadPanel.classList.remove("hidden");
                failedUploads = 0;
                for (const file of files) {
                    activeUploads += 1;
                    const ui = createUploadItem(file);
                    const xhr = new XMLHttpRequest();
                    xhr.open("PUT", basePath + encodedName(file.name));
                    xhr.upload.addEventListener("progress", (event) => {
                        if (!event.lengthComputable) return;
                        const percent = Math.min(100, Math.round((event.loaded / Math.max(event.total, 1)) * 100));
                        ui.fill.style.width = percent + "%";
                        ui.statusEl.textContent = percent + "%";
                        ui.meta.textContent = formatBytes(event.loaded) + " of " + formatBytes(event.total);
                    });
                    xhr.addEventListener("load", () => {
                        activeUploads -= 1;
                        if (xhr.status >= 200 && xhr.status < 300) {
                            ui.fill.style.width = "100%";
                            ui.statusEl.textContent = "Done";
                            ui.statusEl.classList.add("done");
                            ui.meta.textContent = formatBytes(file.size) + " saved";
                        } else {
                            failedUploads += 1;
                            ui.statusEl.textContent = "Failed (" + xhr.status + ")";
                            ui.statusEl.classList.add("error");
                        }
                        finishIfDone();
                    });
                    xhr.addEventListener("error", () => {
                        activeUploads -= 1;
                        failedUploads += 1;
                        ui.statusEl.textContent = "Failed";
                        ui.statusEl.classList.add("error");
                        finishIfDone();
                    });
                    xhr.send(file);
                }
            }

            function finishIfDone() {
                if (activeUploads > 0) return;
                if (failedUploads === 0) {
                    reloadSoon();
                }
            }

            fileInput.addEventListener("change", () => {
                uploadFiles(fileInput.files);
                fileInput.value = "";
            });

            let dragDepth = 0;
            window.addEventListener("dragenter", (event) => {
                event.preventDefault();
                dragDepth += 1;
                dropHint.classList.add("active");
            });
            window.addEventListener("dragover", (event) => {
                event.preventDefault();
            });
            window.addEventListener("dragleave", (event) => {
                event.preventDefault();
                dragDepth = Math.max(0, dragDepth - 1);
                if (dragDepth === 0) {
                    dropHint.classList.remove("active");
                }
            });
            window.addEventListener("drop", (event) => {
                event.preventDefault();
                dragDepth = 0;
                dropHint.classList.remove("active");
                if (event.dataTransfer && event.dataTransfer.files.length) {
                    uploadFiles(event.dataTransfer.files);
                }
            });
        })();
        </script>
        </body>
        </html>
        """#
    }

    private static func breadcrumbHTML(directoryURL: URL, root: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let dirPath = directoryURL.standardizedFileURL.path
        var relativeSegments: [String] = []
        if dirPath.hasPrefix(rootPath + "/") {
            let relative = String(dirPath.dropFirst(rootPath.count + 1))
            relativeSegments = relative.split(separator: "/").map(String.init)
        }

        var html = "<a class=\"crumb\(relativeSegments.isEmpty ? " current" : "")\" href=\"/\">Stash</a>"
        var current = "/"
        let allowed = {
            var set = CharacterSet.urlPathAllowed
            set.remove(charactersIn: "/?#")
            return set
        }()
        for (index, segment) in relativeSegments.enumerated() {
            let encoded = segment.addingPercentEncoding(withAllowedCharacters: allowed) ?? segment
            current += encoded + "/"
            let isCurrent = index == relativeSegments.count - 1
            html += "<span class=\"crumb-sep\">›</span>"
            html += "<a class=\"crumb\(isCurrent ? " current" : "")\" href=\"\(escapeAttribute(current))\">\(escapeHTML(segment))</a>"
        }
        return html
    }

    private static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func escapeAttribute(_ text: String) -> String {
        escapeHTML(text)
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}
