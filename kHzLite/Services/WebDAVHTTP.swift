import Foundation
import Network

struct HTTPRequest {
    let method: String
    let target: String
    let headers: [String: String]
    let resolved: WebDAVTarget
}

struct WebDAVTarget {
    let url: URL
    let relativePath: String
    let isRoot: Bool
}

struct WebDAVResponse {
    enum Body {
        case data(Data)
        case empty(Int64)
        case file(URL, Int64, Int64)
    }

    let status: Int
    var headers: [String: String] = [:]
    let body: Body

    static func text(_ status: Int, _ message: String, headers: [String: String] = [:]) -> WebDAVResponse {
        var allHeaders = headers
        allHeaders["Content-Type"] = "text/plain; charset=utf-8"
        return WebDAVResponse(status: status, headers: allHeaders, body: .data(Data(message.utf8)))
    }
}

enum WebDAVPath {
    static func resolve(_ rawTarget: String, root: URL) -> WebDAVTarget? {
        let pathString: String
        if rawTarget == "*" {
            pathString = "/"
        } else if rawTarget.hasPrefix("/") {
            pathString = rawTarget
        } else if let components = URLComponents(string: rawTarget), !components.path.isEmpty {
            pathString = components.path
        } else {
            return nil
        }

        guard let decoded = pathString.removingPercentEncoding else { return nil }
        guard !decoded.contains("\\") else { return nil }
        let segments = decoded.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        for segment in segments {
            if segment == "." || segment == ".." || segment == ".stash-transfer-tmp" || segment.contains("\0") {
                return nil
            }
        }

        let standardizedRoot = root.standardizedFileURL
        let resolvedRoot = standardizedRoot.resolvingSymlinksInPath().standardizedFileURL
        var targetURL = standardizedRoot
        for segment in segments {
            targetURL.appendPathComponent(segment)
        }
        targetURL = targetURL.standardizedFileURL
        guard targetURL.path == standardizedRoot.path
            || targetURL.path.hasPrefix(standardizedRoot.path + "/") else { return nil }

        let resolvedTarget = targetURL.resolvingSymlinksInPath().standardizedFileURL
        guard resolvedTarget.path == resolvedRoot.path
            || resolvedTarget.path.hasPrefix(resolvedRoot.path + "/") else { return nil }

        let relative = segments.isEmpty ? "/" : "/" + segments.joined(separator: "/")
        return WebDAVTarget(url: targetURL, relativePath: relative, isRoot: segments.isEmpty)
    }

    static func href(for url: URL, root: URL, isDirectory: Bool) -> String {
        let rootPath = root.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        var relative = path
        if path == rootPath {
            relative = "/"
        } else if path.hasPrefix(rootPath + "/") {
            relative = String(path.dropFirst(rootPath.count))
        }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        let encoded = relative
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { String($0).addingPercentEncoding(withAllowedCharacters: allowed) ?? String($0) }
            .joined(separator: "/")
        let base = encoded.isEmpty ? "/" : "/" + encoded
        return isDirectory && !base.hasSuffix("/") ? base + "/" : base
    }
}

final class WebDAVConnection {
    private enum ReadState {
        case headers
        case body
        case finished
    }

    private enum ChunkPhase {
        case sizeLine
        case data
        case dataCRLF
        case trailers
    }

    private let connection: NWConnection
    private weak var server: LocalWebDAVServer?
    private let queue: DispatchQueue
    var onClose: (() -> Void)?

    private var buffer = Data()
    private var state: ReadState = .headers
    private var closed = false
    private var request: HTTPRequest?

    private var isChunked = false
    private var chunkPhase: ChunkPhase = .sizeLine
    private var chunkRemaining = 0
    private var bodyExpectedLength = 0
    private var bodyReceived = 0
    private var bodyData = Data()
    private var bodyFileURL: URL?
    private var bodyFileHandle: FileHandle?
    private var sentContinue = false
    private var uploadTransferID: UUID?
    private var lastProgressReportDate = Date.distantPast
    private var lastProgressReportBytes: Int = 0

    init(connection: NWConnection, server: LocalWebDAVServer, queue: DispatchQueue) {
        self.connection = connection
        self.server = server
        self.queue = queue
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.close()
            default:
                break
            }
        }
        connection.start(queue: queue)
        receive()
    }

    func cancel() {
        close(notify: false)
    }

    private func receive() {
        guard !closed else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty {
                self.buffer.append(data)
                self.processBuffer()
            }
            if error != nil {
                self.close()
                return
            }
            if isComplete {
                if self.state != .finished {
                    self.close()
                }
                return
            }
            if self.state != .finished {
                self.receive()
            }
        }
    }

    private func processBuffer() {
        switch state {
        case .headers:
            guard let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                if buffer.count > 64 * 1024 {
                    send(WebDAVResponse.text(431, "Request headers too large"))
                }
                return
            }
            let headerData = buffer.subdata(in: buffer.startIndex..<headerEnd.lowerBound)
            buffer.removeSubrange(buffer.startIndex..<headerEnd.upperBound)
            guard let parsed = parseHeaders(headerData) else {
                send(WebDAVResponse.text(400, "Bad Request"))
                return
            }
            guard let root = server?.rootURL,
                  let target = WebDAVPath.resolve(parsed.target, root: root) else {
                send(WebDAVResponse.text(403, "Forbidden"))
                return
            }
            let request = HTTPRequest(
                method: parsed.method.uppercased(),
                target: parsed.target,
                headers: parsed.headers,
                resolved: target
            )
            self.request = request

            guard authenticate(request) else {
                send(WebDAVResponse.text(
                    401,
                    "Authentication required",
                    headers: ["WWW-Authenticate": "Basic realm=\"Stash\""]
                ))
                return
            }

            let transferEncoding = request.headers["transfer-encoding"]?.lowercased() ?? ""
            isChunked = transferEncoding.contains("chunked")
            let contentLength = Int(request.headers["content-length"] ?? "0") ?? -1
            guard contentLength >= 0 || isChunked else {
                send(WebDAVResponse.text(400, "Invalid Content-Length"))
                return
            }

            let expectsContinue = request.headers["expect"]?.lowercased().contains("100-continue") ?? false
            if expectsContinue && !sentContinue {
                sentContinue = true
                connection.send(
                    content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8),
                    completion: .contentProcessed { _ in }
                )
            }

            if isChunked {
                state = .body
                guard prepareBodyStorage(isChunked: true, contentLength: 0) else { return }
                if request.method == "PUT" {
                    uploadTransferID = server?.beginUpload(
                        relativePath: request.resolved.relativePath,
                        filename: request.resolved.url.lastPathComponent,
                        totalBytes: nil
                    )
                }
                consumeBodyBuffer()
                return
            }

            if contentLength == 0 && request.method != "PUT" {
                completeRequest()
                return
            }

            guard prepareBodyStorage(isChunked: false, contentLength: contentLength) else { return }
            bodyExpectedLength = contentLength
            state = .body
            if request.method == "PUT" {
                uploadTransferID = server?.beginUpload(
                    relativePath: request.resolved.relativePath,
                    filename: request.resolved.url.lastPathComponent,
                    totalBytes: Int64(contentLength)
                )
            }
            if contentLength == 0 {
                completeRequest()
                return
            }
            consumeBodyBuffer()

        case .body:
            consumeBodyBuffer()

        case .finished:
            break
        }
    }

    private func parseHeaders(_ data: Data) -> (method: String, target: String, headers: [String: String])? {
        guard let string = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return nil
        }
        let lines = string.components(separatedBy: "\r\n")
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty {
                headers[key] = value
            }
        }
        return (parts[0], parts[1], headers)
    }

    private func authenticate(_ request: HTTPRequest) -> Bool {
        guard let header = request.headers["authorization"],
              header.lowercased().hasPrefix("basic "),
              let encoded = header.split(separator: " ", maxSplits: 1).last.map(String.init),
              let data = Data(base64Encoded: encoded),
              let decoded = String(data: data, encoding: .utf8),
              let colon = decoded.firstIndex(of: ":") else {
            return false
        }
        let username = String(decoded[..<colon])
        let password = String(decoded[decoded.index(after: colon)...])
        return server?.authenticate(username: username, password: password) ?? false
    }

    private func prepareBodyStorage(isChunked: Bool, contentLength: Int) -> Bool {
        guard let request, let server else { return false }
        if request.method == "PUT" {
            guard let tempDir = server.temporaryDirectoryURL else {
                send(WebDAVResponse.text(500, "Missing temporary directory"))
                return false
            }
            try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let tempURL = tempDir.appendingPathComponent(UUID().uuidString)
            FileManager.default.createFile(atPath: tempURL.path, contents: nil)
            do {
                bodyFileHandle = try FileHandle(forWritingTo: tempURL)
                bodyFileURL = tempURL
                return true
            } catch {
                send(WebDAVResponse.text(500, "Unable to prepare upload"))
                return false
            }
        }

        let limit = 4 * 1024 * 1024
        if !isChunked && contentLength > limit {
            send(WebDAVResponse.text(413, "Request body too large"))
            return false
        }
        bodyData = Data()
        if !isChunked {
            bodyData.reserveCapacity(min(contentLength, limit))
        }
        return true
    }

    private func consumeBodyBuffer() {
        if isChunked {
            consumeChunkedBody()
        } else {
            let remaining = bodyExpectedLength - bodyReceived
            guard remaining > 0, !buffer.isEmpty else { return }
            let take = min(remaining, buffer.count)
            appendBody(Data(buffer.prefix(take)))
            buffer.removeFirst(take)
            if bodyReceived >= bodyExpectedLength {
                completeRequest()
            }
        }
    }

    private func consumeChunkedBody() {
        while true {
            switch chunkPhase {
            case .sizeLine:
                guard let lineEnd = buffer.range(of: Data("\r\n".utf8)) else { return }
                let lineData = buffer.subdata(in: buffer.startIndex..<lineEnd.lowerBound)
                buffer.removeSubrange(buffer.startIndex..<lineEnd.upperBound)
                guard let rawLine = String(data: lineData, encoding: .ascii) else {
                    send(WebDAVResponse.text(400, "Invalid chunked body"))
                    return
                }
                let line = (rawLine.split(separator: ";").first.map(String.init) ?? "")
                    .trimmingCharacters(in: .whitespaces)
                guard let size = Int(line, radix: 16), size >= 0 else {
                    send(WebDAVResponse.text(400, "Invalid chunked body"))
                    return
                }
                if size == 0 {
                    chunkPhase = .trailers
                } else {
                    chunkRemaining = size
                    chunkPhase = .data
                }
            case .data:
                if buffer.isEmpty { return }
                let take = min(chunkRemaining, buffer.count)
                appendBody(Data(buffer.prefix(take)))
                buffer.removeFirst(take)
                chunkRemaining -= take
                if chunkRemaining == 0 {
                    chunkPhase = .dataCRLF
                }
            case .dataCRLF:
                if buffer.count < 2 { return }
                buffer.removeFirst(2)
                chunkPhase = .sizeLine
            case .trailers:
                if buffer.count >= 2, buffer.starts(with: Data("\r\n".utf8)) {
                    buffer.removeFirst(2)
                    completeRequest()
                    return
                }
                guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else { return }
                buffer.removeSubrange(buffer.startIndex..<end.upperBound)
                completeRequest()
                return
            }
        }
    }

    private func appendBody(_ data: Data) {
        if let bodyFileHandle {
            try? bodyFileHandle.write(contentsOf: data)
        } else {
            bodyData.append(data)
        }
        bodyReceived += data.count
        if let uploadTransferID {
            let now = Date()
            if now.timeIntervalSince(lastProgressReportDate) >= 0.1
                || bodyReceived == bodyExpectedLength
                || bodyReceived - lastProgressReportBytes >= 512 * 1024 {
                lastProgressReportDate = now
                lastProgressReportBytes = bodyReceived
                server?.updateUploadProgress(id: uploadTransferID, bytes: Int64(bodyReceived))
            }
        }
    }

    private func completeRequest() {
        guard state != .finished, let request, let server else { return }
        state = .finished
        try? bodyFileHandle?.close()
        bodyFileHandle = nil
        let response = WebDAVHandler.handle(
            request: request,
            bodyData: bodyData,
            bodyFileURL: bodyFileURL,
            server: server
        )
        if let uploadTransferID {
            let success = response.status == 201 || response.status == 204
            server.finishUpload(id: uploadTransferID, success: success)
            self.uploadTransferID = nil
        }
        send(response)
    }

    private func send(_ response: WebDAVResponse) {
        state = .finished
        let reason = WebDAVHandler.reasonPhrase(for: response.status)
        let length: Int64
        switch response.body {
        case .data(let data):
            length = Int64(data.count)
        case .empty(let declaredLength):
            length = declaredLength
        case .file(_, _, let fileLength):
            length = fileLength
        }

        var headers = response.headers
        headers["Content-Length"] = String(length)
        headers["Connection"] = "close"
        headers["Server"] = "Stash WebDAV"
        headers["Date"] = WebDAVHandler.rfc1123Date(Date())

        var head = "HTTP/1.1 \(response.status) \(reason)\r\n"
        for (key, value) in headers {
            head += "\(key): \(value)\r\n"
        }
        head += "\r\n"
        let headData = Data(head.utf8)

        switch response.body {
        case .data(let data):
            var payload = headData
            payload.append(data)
            sendDataAndClose(payload)
        case .empty:
            sendDataAndClose(headData)
        case .file(let url, let start, let fileLength):
            connection.send(content: headData, completion: .contentProcessed { [weak self] error in
                guard error == nil else {
                    self?.close()
                    return
                }
                self?.streamFile(url: url, start: start, length: fileLength)
            })
        }
    }

    private func sendDataAndClose(_ data: Data) {
        guard !closed else { return }
        let chunkSize = 32 * 1024
        let chunk = data.count > chunkSize ? Data(data.prefix(chunkSize)) : data
        let remaining = data.count > chunkSize ? Data(data.dropFirst(chunkSize)) : Data()
        if remaining.isEmpty {
            connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
                guard let self else { return }
                if error == nil {
                    self.finishSending()
                } else {
                    self.close()
                }
            })
            return
        }
        connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            guard error == nil else {
                self.close()
                return
            }
            self.sendDataAndClose(remaining)
        })
    }

    private func finishSending() {
        guard !closed else { return }
        connection.send(
            content: nil,
            contentContext: .finalMessage,
            isComplete: true,
            completion: .contentProcessed { [weak self] _ in
                guard let self, !self.closed else { return }
                self.connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] _, _, _, _ in
                    self?.close()
                }
                self.queue.asyncAfter(deadline: .now() + 5) { [weak self] in
                    self?.close()
                }
            }
        )
    }

    private func streamFile(url: URL, start: Int64, length: Int64) {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            close()
            return
        }
        do {
            try handle.seek(toOffset: UInt64(max(0, start)))
        } catch {
            try? handle.close()
            close()
            return
        }
        streamFileChunk(handle: handle, remaining: length)
    }

    private func streamFileChunk(handle: FileHandle, remaining: Int64) {
        guard !closed else {
            try? handle.close()
            return
        }
        if remaining <= 0 {
            try? handle.close()
            finishSending()
            return
        }
        let readSize = Int(min(remaining, 32 * 1024))
        do {
            guard let chunk = try handle.read(upToCount: readSize), !chunk.isEmpty else {
                try? handle.close()
                close()
                return
            }
            connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
                if error != nil {
                    try? handle.close()
                    self?.close()
                    return
                }
                self?.streamFileChunk(handle: handle, remaining: remaining - Int64(chunk.count))
            })
        } catch {
            try? handle.close()
            close()
        }
    }

    private func close(notify: Bool = true) {
        guard !closed else { return }
        closed = true
        try? bodyFileHandle?.close()
        bodyFileHandle = nil
        if let bodyFileURL {
            try? FileManager.default.removeItem(at: bodyFileURL)
        }
        if let uploadTransferID {
            server?.cancelUpload(id: uploadTransferID)
            self.uploadTransferID = nil
        }
        connection.cancel()
        if notify {
            onClose?()
        }
    }
}
