import Foundation

enum WebDAVBrowserUI {
    static func directoryPage(directoryURL: URL, root: URL) -> String {
        let baseHref = WebDAVPath.href(for: directoryURL, root: root, isDirectory: true)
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
            --border: rgba(255,255,255,.10);
            --text: #FAFAFA;
            --muted: #A3A3A3;
            --faint: #737373;
            --accent: #FFFFFF;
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
        .page { width: min(760px, calc(100% - 32px)); margin: 0 auto; padding: 28px 0 80px; }
        .topbar { display: flex; align-items: center; justify-content: space-between; gap: 16px; padding: 10px 2px 26px; }
        .brand { display: flex; align-items: center; gap: 14px; min-width: 0; }
        .brand-logo { height: 24px; width: auto; display: block; }
        .brand-wordmark { font-size: 22px; font-weight: 800; letter-spacing: .08em; }
        .brand-divider { width: 1px; height: 24px; background: var(--border); }
        .brand-page { color: var(--muted); font-size: 15px; font-weight: 500; white-space: nowrap; }
        .pill { display: inline-flex; align-items: center; gap: 7px; color: var(--muted); font-size: 12px; font-weight: 600; border: 1px solid var(--border); background: rgba(255,255,255,.04); border-radius: 999px; padding: 7px 12px; white-space: nowrap; }
        .pill-dot { width: 7px; height: 7px; border-radius: 50%; background: var(--text); box-shadow: 0 0 10px rgba(255,255,255,.35); }
        .drop-zone {
            border: 1.5px dashed rgba(255,255,255,.22);
            border-radius: 24px;
            background: rgba(17,17,17,.78);
            padding: 68px 24px;
            text-align: center;
            transition: border-color .18s, background .18s, transform .18s;
            backdrop-filter: blur(22px);
            -webkit-backdrop-filter: blur(22px);
        }
        .drop-zone.dragging {
            border-color: rgba(255,255,255,.65);
            background: rgba(255,255,255,.07);
            transform: scale(1.006);
        }
        .drop-icon { width: 44px; height: 44px; margin: 0 auto 18px; color: var(--muted); }
        .drop-icon svg { width: 100%; height: 100%; fill: none; stroke: currentColor; stroke-width: 1.5; stroke-linecap: round; stroke-linejoin: round; }
        .drop-zone h1 { margin: 0; font-size: 22px; font-weight: 700; letter-spacing: -.01em; }
        .drop-zone p { margin: 8px 0 24px; color: var(--muted); font-size: 13.5px; }
        .drop-actions { display: flex; align-items: center; justify-content: center; gap: 10px; flex-wrap: wrap; }
        .btn { appearance: none; border: 1px solid var(--border); background: rgba(255,255,255,.075); color: var(--text); border-radius: 999px; padding: 10px 17px; font-size: 13.5px; font-weight: 650; cursor: pointer; transition: transform .12s, background .15s, border-color .15s; }
        .btn:hover { background: rgba(255,255,255,.13); border-color: rgba(255,255,255,.16); }
        .btn:active { transform: scale(.97); }
        .btn.primary { background: var(--accent); border-color: transparent; color: #000000; }
        .btn.primary:hover { background: #D4D4D4; }
        .footer-note { color: var(--faint); font-size: 12px; text-align: center; padding: 18px 12px 0; }
        .upload-panel { position: fixed; right: 18px; bottom: 18px; width: min(380px, calc(100% - 36px)); background: rgba(17,17,17,.96); border: 1px solid var(--border); border-radius: 18px; box-shadow: 0 20px 60px rgba(0,0,0,.55); backdrop-filter: blur(22px); -webkit-backdrop-filter: blur(22px); overflow: hidden; z-index: 10; }
        .upload-panel.hidden { display: none; }
        .upload-header { padding: 12px 15px; display: flex; align-items: center; justify-content: space-between; gap: 12px; font-size: 13px; font-weight: 700; border-bottom: 1px solid var(--border); }
        .upload-close { background: transparent; border: 0; color: var(--muted); cursor: pointer; font-size: 16px; line-height: 1; padding: 4px; }
        .upload-list { max-height: 260px; overflow: auto; padding: 6px 0; }
        .upload-item { padding: 9px 15px; }
        .upload-top { display: flex; justify-content: space-between; gap: 10px; font-size: 12.5px; margin-bottom: 6px; }
        .upload-name { font-weight: 600; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
        .upload-status { color: var(--muted); white-space: nowrap; }
        .upload-status.done { color: var(--text); }
        .upload-status.error { color: var(--text); }
        .track { height: 6px; border-radius: 999px; background: rgba(255,255,255,.10); overflow: hidden; }
        .track-fill { height: 100%; width: 0%; border-radius: inherit; background: var(--accent); transition: width .15s linear; }
        .upload-meta { color: var(--faint); font-size: 11px; margin-top: 5px; }
        @media (max-width: 560px) {
            .page { width: calc(100% - 20px); padding-top: 16px; }
            .topbar { padding-bottom: 16px; }
            .brand-page, .pill { display: none; }
            .drop-zone { padding: 52px 18px; }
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

            <main class="drop-zone" id="dropZone">
                <div class="drop-icon" aria-hidden="true">
                    <svg viewBox="0 0 24 24"><path d="M12 16V4m0 0L7.5 8.5M12 4l4.5 4.5M4 15v3.5A1.5 1.5 0 0 0 5.5 20h13a1.5 1.5 0 0 0 1.5-1.5V15"/></svg>
                </div>
                <h1>Drop songs or folders here</h1>
                <p>They'll upload directly to your Stash folder.</p>
                <div class="drop-actions">
                    <button class="btn primary" type="button" id="uploadFilesBtn">Upload Files</button>
                    <button class="btn" type="button" id="uploadFolderBtn">Upload Folder</button>
                </div>
                <input id="fileInput" type="file" multiple hidden>
                <input id="folderInput" type="file" webkitdirectory multiple hidden>
            </main>

            <p class="footer-note">Uploaded music appears in the app automatically.</p>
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
            const dropZone = document.getElementById("dropZone");
            const uploadPanel = document.getElementById("uploadPanel");
            const uploadList = document.getElementById("uploadList");
            const uploadClose = document.getElementById("uploadClose");
            const fileInput = document.getElementById("fileInput");
            const folderInput = document.getElementById("folderInput");
            const uploadFilesBtn = document.getElementById("uploadFilesBtn");
            const uploadFolderBtn = document.getElementById("uploadFolderBtn");
            const createdDirectories = new Set();
            let activeUploads = 0;
            let failedUploads = 0;
            let uploadedCount = 0;

            function pathSegments(path) {
                return String(path || "")
                    .replace(/\\/g, "/")
                    .split("/")
                    .filter((part) => part && part !== "." && part !== "..");
            }

            function encodedPath(segments) {
                return segments.map(encodeURIComponent).join("/");
            }

            function registerDirectory(batch, segments) {
                if (!segments.length) return;
                const key = encodedPath(segments);
                batch.directories.set(key, segments);
                if (segments.length > 1) {
                    registerDirectory(batch, segments.slice(0, -1));
                }
            }

            function addFile(batch, file, path) {
                const segments = pathSegments(path);
                if (!segments.length) return;
                batch.files.push({ file, segments });
                registerDirectory(batch, segments.slice(0, -1));
            }

            function newBatch() {
                return { files: [], directories: new Map() };
            }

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

            function createUploadItem(name, size) {
                const item = document.createElement("div");
                item.className = "upload-item";
                const top = document.createElement("div");
                top.className = "upload-top";
                const nameEl = document.createElement("span");
                nameEl.className = "upload-name";
                nameEl.textContent = name;
                const statusEl = document.createElement("span");
                statusEl.className = "upload-status";
                statusEl.textContent = "Waiting";
                top.appendChild(nameEl);
                top.appendChild(statusEl);
                const track = document.createElement("div");
                track.className = "track";
                const fill = document.createElement("div");
                fill.className = "track-fill";
                track.appendChild(fill);
                const meta = document.createElement("div");
                meta.className = "upload-meta";
                meta.textContent = formatBytes(size);
                item.appendChild(top);
                item.appendChild(track);
                item.appendChild(meta);
                uploadList.prepend(item);
                return { statusEl, fill, meta };
            }

            async function ensureDirectories(segments) {
                const key = encodedPath(segments);
                if (createdDirectories.has(key)) return;
                const response = await fetch(basePath + key, {
                    method: "MKCOL",
                    credentials: "same-origin"
                });
                if (!response.ok && response.status !== 405) {
                    throw new Error("Could not create folder (" + response.status + ")");
                }
                createdDirectories.add(key);
            }

            function uploadFile(item) {
                const relative = encodedPath(item.segments);
                const displayName = item.segments.join("/");
                const ui = createUploadItem(displayName, item.file.size);
                activeUploads += 1;
                return new Promise((resolve) => {
                    const xhr = new XMLHttpRequest();
                    xhr.open("PUT", basePath + relative);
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
                            uploadedCount += 1;
                            ui.fill.style.width = "100%";
                            ui.statusEl.textContent = "Done";
                            ui.statusEl.classList.add("done");
                            ui.meta.textContent = formatBytes(item.file.size) + " saved";
                        } else {
                            failedUploads += 1;
                            ui.statusEl.textContent = "Failed (" + xhr.status + ")";
                            ui.statusEl.classList.add("error");
                        }
                        resolve();
                    });
                    xhr.addEventListener("error", () => {
                        activeUploads -= 1;
                        failedUploads += 1;
                        ui.statusEl.textContent = "Failed";
                        ui.statusEl.classList.add("error");
                        resolve();
                    });
                    xhr.send(item.file);
                });
            }

            async function uploadBatch(batch) {
                if (!batch.files.length && !batch.directories.size) return;
                uploadPanel.classList.remove("hidden");
                failedUploads = 0;
                uploadedCount = 0;
                const directories = Array.from(batch.directories.values())
                    .sort((a, b) => a.length - b.length);
                try {
                    for (const segments of directories) {
                        await ensureDirectories(segments);
                    }
                } catch (error) {
                    window.alert("Could not create folders: " + error.message);
                    return;
                }
                for (const item of batch.files) {
                    await uploadFile(item);
                }
                if (failedUploads === 0 && (uploadedCount > 0 || directories.length > 0)) {
                    setTimeout(() => window.location.reload(), 650);
                }
            }

            function batchFromFileList(fileList, useRelativePath) {
                const batch = newBatch();
                for (const file of Array.from(fileList || [])) {
                    const path = useRelativePath ? (file.webkitRelativePath || file.name) : file.name;
                    addFile(batch, file, path);
                }
                return batch;
            }

            function readEntry(entry, batch) {
                return new Promise((resolve) => {
                    if (entry.isFile) {
                        entry.file((file) => {
                            addFile(batch, file, entry.fullPath.replace(/^\/+/, ""));
                            resolve();
                        }, () => resolve());
                    } else if (entry.isDirectory) {
                        const segments = pathSegments(entry.fullPath);
                        if (segments.length) {
                            registerDirectory(batch, segments);
                        }
                        const reader = entry.createReader();
                        const readNext = () => {
                            reader.readEntries(async (entries) => {
                                if (!entries.length) {
                                    resolve();
                                    return;
                                }
                                await Promise.all(entries.map((child) => readEntry(child, batch)));
                                readNext();
                            }, () => resolve());
                        };
                        readNext();
                    } else {
                        resolve();
                    }
                });
            }

            async function handleDrop(event) {
                const batch = newBatch();
                const items = event.dataTransfer ? Array.from(event.dataTransfer.items || []) : [];
                const entries = [];
                for (const item of items) {
                    if (item.kind !== "file" || typeof item.webkitGetAsEntry !== "function") continue;
                    const entry = item.webkitGetAsEntry();
                    if (entry) entries.push(entry);
                }
                if (entries.length) {
                    await Promise.all(entries.map((entry) => readEntry(entry, batch)));
                } else if (event.dataTransfer && event.dataTransfer.files) {
                    for (const file of Array.from(event.dataTransfer.files)) {
                        addFile(batch, file, file.name);
                    }
                }
                await uploadBatch(batch);
            }

            uploadFilesBtn.addEventListener("click", () => fileInput.click());
            uploadFolderBtn.addEventListener("click", () => folderInput.click());
            uploadClose.addEventListener("click", () => uploadPanel.classList.add("hidden"));

            fileInput.addEventListener("change", () => {
                const batch = batchFromFileList(fileInput.files, false);
                fileInput.value = "";
                uploadBatch(batch);
            });
            folderInput.addEventListener("change", () => {
                const batch = batchFromFileList(folderInput.files, true);
                folderInput.value = "";
                uploadBatch(batch);
            });

            let dragDepth = 0;
            window.addEventListener("dragenter", (event) => {
                event.preventDefault();
                dragDepth += 1;
                dropZone.classList.add("dragging");
            });
            window.addEventListener("dragover", (event) => {
                event.preventDefault();
            });
            window.addEventListener("dragleave", (event) => {
                event.preventDefault();
                dragDepth = Math.max(0, dragDepth - 1);
                if (dragDepth === 0) {
                    dropZone.classList.remove("dragging");
                }
            });
            window.addEventListener("drop", (event) => {
                event.preventDefault();
                dragDepth = 0;
                dropZone.classList.remove("dragging");
                handleDrop(event);
            });
        })();
        </script>
        </body>
        </html>
        """#
    }

    private static func escapeAttribute(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}
