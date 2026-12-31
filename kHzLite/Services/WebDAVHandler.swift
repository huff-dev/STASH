import Foundation
import UniformTypeIdentifiers

enum WebDAVHandler {
    static let maxPropfindEntries = 5000

    static func reasonPhrase(for status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 201: return "Created"
        case 204: return "No Content"
        case 206: return "Partial Content"
        case 207: return "Multi-Status"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 409: return "Conflict"
        case 412: return "Precondition Failed"
        case 413: return "Payload Too Large"
        case 416: return "Range Not Satisfiable"
        case 423: return "Locked"
        case 431: return "Request Header Fields Too Large"
        case 500: return "Internal Server Error"
        case 501: return "Not Implemented"
        default: return "Error"
        }
    }

    static func rfc1123Date(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.string(from: date)
    }

    static func handle(
        request: HTTPRequest,
        bodyData: Data,
        bodyFileURL: URL?,
        server: LocalWebDAVServer
    ) -> WebDAVResponse {
        guard let root = server.rootURL else {
            return .text(500, "Storage unavailable")
        }
        switch request.method {
        case "OPTIONS":
            return WebDAVResponse(
                status: 200,
                headers: [
                    "DAV": "1, 2",
                    "MS-Author-Via": "DAV",
                    "Allow": "OPTIONS, GET, HEAD, PUT, DELETE, PROPFIND, PROPPATCH, MKCOL, COPY, MOVE, LOCK, UNLOCK"
                ],
                body: .empty(0)
            )
        case "GET", "HEAD":
            if let artworkResponse = artworkResponse(request, root: root) {
                return artworkResponse
            }
            return get(request, root: root)
        case "PUT":
            return put(request, bodyFileURL: bodyFileURL, server: server)
        case "DELETE":
            return delete(request, server: server)
        case "MKCOL":
            return makeCollection(request, server: server)
        case "MOVE", "COPY":
            return moveOrCopy(request, isMove: request.method == "MOVE", server: server, root: root)
        case "PROPFIND":
            return propfind(request, root: root)
        case "PROPPATCH":
            let href = WebDAVPath.href(for: request.resolved.url, root: root, isDirectory: isDirectory(request.resolved.url))
            let xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?><D:multistatus xmlns:D=\"DAV:\"><D:response><D:href>\(escapeXML(href))</D:href><D:propstat><D:prop/><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response></D:multistatus>"
            return WebDAVResponse(
                status: 207,
                headers: ["Content-Type": "application/xml; charset=utf-8"],
                body: .data(Data(xml.utf8))
            )
        case "LOCK":
            return lock(request, root: root)
        case "UNLOCK":
            return WebDAVResponse(status: 204, headers: [:], body: .empty(0))
        default:
            return .text(405, "Method Not Allowed")
        }
    }

    private static func artworkResponse(_ request: HTTPRequest, root: URL) -> WebDAVResponse? {
        let prefix = "/__stash-artwork/"
        let relative = request.resolved.relativePath
        guard relative.hasPrefix(prefix) else { return nil }
        let artworkRelativePath = String(relative.dropFirst(prefix.count))
        guard let target = WebDAVPath.resolve("/" + artworkRelativePath, root: root),
              isDirectory(target.url) == false,
              FileManager.default.fileExists(atPath: target.url.path) else {
            return .text(404, "Not Found")
        }
        let data: Data?
        if let cachedURL = LibraryStore.cachedFolderArtworkFileURL(forRelativePath: artworkRelativePath) {
            data = try? Data(contentsOf: cachedURL)
        } else {
            data = LibraryStore.folderArtworkData(for: target.url, maxDimension: 360)
        }
        guard let data else {
            return .text(404, "Not Found")
        }
        let headers = [
            "Content-Type": "image/jpeg",
            "Cache-Control": "private, max-age=3600"
        ]
        if request.method == "HEAD" {
            return WebDAVResponse(status: 200, headers: headers, body: .empty(Int64(data.count)))
        }
        return WebDAVResponse(status: 200, headers: headers, body: .data(data))
    }

    private static func get(_ request: HTTPRequest, root: URL) -> WebDAVResponse {
        let url = request.resolved.url
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            return .text(404, "Not Found")
        }
        if isDir.boolValue {
            let html = WebDAVBrowserUI.directoryPage(directoryURL: url, root: root)
            let data = Data(html.utf8)
            let headers = [
                "Content-Type": "text/html; charset=utf-8",
                "Cache-Control": "no-store"
            ]
            if request.method == "HEAD" {
                return WebDAVResponse(status: 200, headers: headers, body: .empty(Int64(data.count)))
            }
            return WebDAVResponse(status: 200, headers: headers, body: .data(data))
        }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return .text(404, "Not Found")
        }
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let modDate = (attributes[.modificationDate] as? Date) ?? Date()
        let mime = mimeType(for: url) ?? "application/octet-stream"
        let etag = "\"\(size)-\(Int64(modDate.timeIntervalSince1970))\""

        var status = 200
        var start: Int64 = 0
        var end: Int64 = size > 0 ? size - 1 : -1
        var headers: [String: String] = [
            "Content-Type": mime,
            "Accept-Ranges": "bytes",
            "Last-Modified": rfc1123Date(modDate),
            "ETag": etag
        ]
        if request.method == "HEAD" {
            return WebDAVResponse(status: 200, headers: headers, body: .empty(size))
        }

        if let rangeHeader = request.headers["range"], rangeHeader.lowercased().hasPrefix("bytes=") {
            let spec = rangeHeader.dropFirst(6).split(separator: ",").first.map(String.init) ?? ""
            let parts = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if parts.count == 2 {
                let startString = parts[0].trimmingCharacters(in: .whitespaces)
                let endString = parts[1].trimmingCharacters(in: .whitespaces)
                if startString.isEmpty, let suffix = Int64(endString), suffix > 0 {
                    start = max(0, size - suffix)
                    end = size - 1
                } else if let explicitStart = Int64(startString) {
                    start = explicitStart
                    if !endString.isEmpty, let explicitEnd = Int64(endString) {
                        end = min(explicitEnd, size - 1)
                    } else {
                        end = size - 1
                    }
                }
                if start < 0 || start >= max(size, 1) || end < start {
                    return WebDAVResponse(
                        status: 416,
                        headers: ["Content-Range": "bytes */\(size)"],
                        body: .empty(0)
                    )
                }
                status = 206
                headers["Content-Range"] = "bytes \(start)-\(end)/\(size)"
            }
        }

        let length = max(0, end - start + 1)
        return WebDAVResponse(status: status, headers: headers, body: .file(url, start, length))
    }

    private static func put(
        _ request: HTTPRequest,
        bodyFileURL: URL?,
        server: LocalWebDAVServer
    ) -> WebDAVResponse {
        guard !request.resolved.isRoot, let tempURL = bodyFileURL else {
            return .text(400, "Bad Request")
        }
        let destination = request.resolved.url
        let fm = FileManager.default
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: destination.path, isDirectory: &isDir), isDir.boolValue {
            try? fm.removeItem(at: tempURL)
            return .text(405, "Cannot overwrite a folder")
        }
        let parent = destination.deletingLastPathComponent()
        var parentIsDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &parentIsDir), parentIsDir.boolValue else {
            try? fm.removeItem(at: tempURL)
            return .text(409, "Parent folder does not exist")
        }
        let existed = fm.fileExists(atPath: destination.path)
        do {
            if existed {
                try fm.removeItem(at: destination)
            }
            try fm.moveItem(at: tempURL, to: destination)
            server.notifyFolderChanged()
            return WebDAVResponse(status: existed ? 204 : 201, headers: [:], body: .empty(0))
        } catch {
            try? fm.removeItem(at: tempURL)
            return .text(500, error.localizedDescription)
        }
    }

    private static func delete(_ request: HTTPRequest, server: LocalWebDAVServer) -> WebDAVResponse {
        guard !request.resolved.isRoot else { return .text(403, "Cannot delete the Stash root") }
        let url = request.resolved.url
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .text(404, "Not Found")
        }
        do {
            try FileManager.default.removeItem(at: url)
            server.notifyFolderChanged()
            return WebDAVResponse(status: 204, headers: [:], body: .empty(0))
        } catch {
            return .text(500, error.localizedDescription)
        }
    }

    private static func makeCollection(_ request: HTTPRequest, server: LocalWebDAVServer) -> WebDAVResponse {
        guard !request.resolved.isRoot else { return .text(405, "Already exists") }
        let url = request.resolved.url
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            return .text(405, "Already exists")
        }
        let parent = url.deletingLastPathComponent()
        var parentIsDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &parentIsDir), parentIsDir.boolValue else {
            return .text(409, "Parent folder does not exist")
        }
        do {
            try fm.createDirectory(at: url, withIntermediateDirectories: false)
            server.notifyFolderChanged()
            return WebDAVResponse(status: 201, headers: [:], body: .empty(0))
        } catch {
            return .text(500, error.localizedDescription)
        }
    }

    private static func moveOrCopy(
        _ request: HTTPRequest,
        isMove: Bool,
        server: LocalWebDAVServer,
        root: URL
    ) -> WebDAVResponse {
        guard !request.resolved.isRoot else { return .text(403, "Cannot move the Stash root") }
        guard let destinationHeader = request.headers["destination"],
              let destination = WebDAVPath.resolve(destinationHeader, root: root) else {
            return .text(400, "Missing or invalid Destination")
        }
        guard !destination.isRoot else { return .text(403, "Forbidden destination") }
        let source = request.resolved.url
        let destinationURL = destination.url
        if source.standardizedFileURL.path == destinationURL.standardizedFileURL.path {
            return .text(403, "Source and destination are identical")
        }
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { return .text(404, "Not Found") }

        var sourceIsDir: ObjCBool = false
        fm.fileExists(atPath: source.path, isDirectory: &sourceIsDir)
        if sourceIsDir.boolValue {
            let sourcePrefix = source.standardizedFileURL.path + "/"
            if destinationURL.standardizedFileURL.path.hasPrefix(sourcePrefix) {
                return .text(403, "Cannot copy or move a folder into itself")
            }
        }

        let parent = destinationURL.deletingLastPathComponent()
        var parentIsDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &parentIsDir), parentIsDir.boolValue else {
            return .text(409, "Destination parent folder does not exist")
        }

        let overwrite = (request.headers["overwrite"] ?? "T").uppercased() != "F"
        let destinationExisted = fm.fileExists(atPath: destinationURL.path)
        if destinationExisted {
            guard overwrite else { return .text(412, "Destination exists") }
            do {
                try fm.removeItem(at: destinationURL)
            } catch {
                return .text(500, error.localizedDescription)
            }
        }

        do {
            if isMove {
                try fm.moveItem(at: source, to: destinationURL)
            } else {
                try fm.copyItem(at: source, to: destinationURL)
            }
            server.notifyFolderChanged()
            return WebDAVResponse(status: destinationExisted ? 204 : 201, headers: [:], body: .empty(0))
        } catch {
            return .text(500, error.localizedDescription)
        }
    }

    private static func propfind(_ request: HTTPRequest, root: URL) -> WebDAVResponse {
        let url = request.resolved.url
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            return .text(404, "Not Found")
        }
        let depth = (request.headers["depth"] ?? "infinity").lowercased()
        if depth == "infinity" {
            return .text(403, "Propfind depth infinity is not supported")
        }
        var entries: [URL] = [url]
        if depth == "1", isDir.boolValue {
            if let children = try? fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                let sorted = children.sorted {
                    $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending
                }
                entries.append(contentsOf: sorted.prefix(maxPropfindEntries))
            }
        }

        var xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<D:multistatus xmlns:D=\"DAV:\">\n"
        for entryURL in entries {
            var entryIsDir: ObjCBool = false
            guard fm.fileExists(atPath: entryURL.path, isDirectory: &entryIsDir) else { continue }
            let attributes = (try? fm.attributesOfItem(atPath: entryURL.path)) ?? [:]
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            let modDate = (attributes[.modificationDate] as? Date) ?? Date()
            let created = (attributes[.creationDate] as? Date) ?? modDate
            let href = WebDAVPath.href(for: entryURL, root: root, isDirectory: entryIsDir.boolValue)
            let displayName = entryURL.lastPathComponent
            let mime = entryIsDir.boolValue ? nil : mimeType(for: entryURL)
            xml += "<D:response>\n<D:href>\(escapeXML(href))</D:href>\n<D:propstat>\n<D:prop>\n"
            xml += "<D:displayname>\(escapeXML(displayName))</D:displayname>\n"
            if entryIsDir.boolValue {
                xml += "<D:resourcetype><D:collection/></D:resourcetype>\n"
            } else {
                xml += "<D:resourcetype/>\n"
                xml += "<D:getcontentlength>\(size)</D:getcontentlength>\n"
                if let mime {
                    xml += "<D:getcontenttype>\(escapeXML(mime))</D:getcontenttype>\n"
                }
            }
            xml += "<D:getlastmodified>\(rfc1123Date(modDate))</D:getlastmodified>\n"
            xml += "<D:creationdate>\(iso8601Date(created))</D:creationdate>\n"
            xml += "<D:getetag>\"\(size)-\(Int64(modDate.timeIntervalSince1970))\"</D:getetag>\n"
            xml += "</D:prop>\n<D:status>HTTP/1.1 200 OK</D:status>\n</D:propstat>\n</D:response>\n"
        }
        xml += "</D:multistatus>"
        return WebDAVResponse(
            status: 207,
            headers: ["Content-Type": "application/xml; charset=utf-8"],
            body: .data(Data(xml.utf8))
        )
    }

    private static func lock(_ request: HTTPRequest, root: URL) -> WebDAVResponse {
        let token = "urn:uuid:\(UUID().uuidString)"
        let href = WebDAVPath.href(for: request.resolved.url, root: root, isDirectory: isDirectory(request.resolved.url))
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <D:prop xmlns:D="DAV:"><D:lockdiscovery><D:activelock><D:locktype><D:write/></D:locktype><D:lockscope><D:exclusive/></D:lockscope><D:depth>infinity</D:depth><D:timeout>Second-600</D:timeout><D:locktoken><D:href>\(escapeXML(token))</D:href></D:locktoken><D:lockroot><D:href>\(escapeXML(href))</D:href></D:lockroot></D:activelock></D:lockdiscovery></D:prop>
        """
        return WebDAVResponse(
            status: 200,
            headers: [
                "Content-Type": "application/xml; charset=utf-8",
                "Lock-Token": "<\(token)>"
            ],
            body: .data(Data(xml.utf8))
        )
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        return isDir.boolValue
    }

    private static func mimeType(for url: URL) -> String? {
        let ext = url.pathExtension
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return nil }
        return type.preferredMIMEType
    }

    private static func iso8601Date(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private static func escapeXML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
