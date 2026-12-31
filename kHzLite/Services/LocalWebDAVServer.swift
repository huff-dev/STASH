import Foundation
import Network
import Observation
import Security
import UIKit

extension Notification.Name {
    static let stashTransferFolderChanged = Notification.Name("stashTransferFolderChanged")
}

enum TransferState: String, Codable {
    case uploading
    case completed
    case failed
    case cancelled
}

struct TransferRecord: Codable, Identifiable, Equatable {
    let id: UUID
    let filename: String
    let relativePath: String
    let totalBytes: Int64?
    var transferredBytes: Int64
    var state: TransferState
    let date: Date

    var progress: Double? {
        guard let totalBytes, totalBytes > 0 else { return nil }
        return min(max(Double(transferredBytes) / Double(totalBytes), 0), 1)
    }
}

@Observable
final class LocalWebDAVServer {
    static let shared = LocalWebDAVServer()
    static let port: UInt16 = 8443
    static let logoPNGData: Data? = {
        guard let image = UIImage(named: "Logo") else { return nil }
        let height: CGFloat = 72
        let scale = height / max(image.size.height, 1)
        let size = CGSize(width: image.size.width * scale, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }.pngData()
    }()

    private(set) var isEnabled: Bool
    private(set) var isRunning = false
    private(set) var statusMessage = "Off"
    private(set) var certificateFingerprint: String?
    var errorMessage: String?
    private(set) var username: String
    private(set) var password: String
    private(set) var transfers: [TransferRecord] = []

    private static let credentialsService = "com.khzlite.stash.transfer.credentials"
    private static let usernameAccount = "username"
    private static let passwordAccount = "password"
    private static let enabledKey = "stash.transfer.localServerEnabled.v1"
    private static let transfersKey = "stash.transfer.recentTransfers.v1"

    private let queue = DispatchQueue(label: "com.khzlite.webdav", qos: .userInitiated)
    private let credentialLock = NSLock()
    private var storedUsername: String
    private var storedPassword: String
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: WebDAVConnection] = [:]
    private var observers: [NSObjectProtocol] = []

    var rootURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
            .first?.standardizedFileURL
    }

    var temporaryDirectoryURL: URL? {
        rootURL?.appendingPathComponent(".stash-transfer-tmp", isDirectory: true)
    }

    private init() {
        _ = Self.logoPNGData
        let defaults = UserDefaults.standard
        self.isEnabled = defaults.bool(forKey: Self.enabledKey)

        let savedUsername = KeychainStore.string(
            service: Self.credentialsService,
            account: Self.usernameAccount
        )
        let savedPassword = KeychainStore.string(
            service: Self.credentialsService,
            account: Self.passwordAccount
        )
        let resolvedUsername = (savedUsername?.isEmpty == false) ? savedUsername! : "stash"
        let resolvedPassword = (savedPassword?.isEmpty == false) ? savedPassword! : Self.generatePassword()
        self.username = resolvedUsername
        self.password = resolvedPassword
        self.storedUsername = resolvedUsername
        self.storedPassword = resolvedPassword
        if savedUsername == nil {
            KeychainStore.setString(resolvedUsername, service: Self.credentialsService, account: Self.usernameAccount)
        }
        if savedPassword == nil {
            KeychainStore.setString(resolvedPassword, service: Self.credentialsService, account: Self.passwordAccount)
        }

        self.transfers = Self.loadRecentTransfers()

        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isRunning else { return }
            self.stop(keepingEnabled: true)
            DispatchQueue.main.async {
                self.statusMessage = "Paused while app is in the background"
            }
        })
        observers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isEnabled else { return }
            self.start()
        })
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private static func generatePassword() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789")
        return String((0..<14).map { _ in alphabet.randomElement() ?? "x" })
    }

    func activateIfNeeded() {
        guard isEnabled, !isRunning else { return }
        start()
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        if enabled {
            start()
        } else {
            stop(keepingEnabled: false)
        }
    }

    @discardableResult
    func updateCredentials(username newUsername: String, password newPassword: String) -> Bool {
        let trimmedUsername = newUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUsername.isEmpty, !newPassword.isEmpty else { return false }
        KeychainStore.setString(trimmedUsername, service: Self.credentialsService, account: Self.usernameAccount)
        KeychainStore.setString(newPassword, service: Self.credentialsService, account: Self.passwordAccount)
        credentialLock.lock()
        storedUsername = trimmedUsername
        storedPassword = newPassword
        credentialLock.unlock()
        DispatchQueue.main.async {
            self.username = trimmedUsername
            self.password = newPassword
            self.errorMessage = nil
        }
        return true
    }

    func authenticate(username candidateUsername: String, password candidatePassword: String) -> Bool {
        credentialLock.lock()
        let expectedUsername = storedUsername
        let expectedPassword = storedPassword
        credentialLock.unlock()
        return constantTimeEquals(candidateUsername, expectedUsername)
            && constantTimeEquals(candidatePassword, expectedPassword)
    }

    private func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        var difference = a.count ^ b.count
        let count = max(a.count, b.count)
        for index in 0..<count {
            let left = index < a.count ? a[index] : 0
            let right = index < b.count ? b[index] : 0
            difference |= Int(left ^ right)
        }
        return difference == 0
    }

    func start() {
        guard !isRunning else { return }
        do {
            let identity = try SelfSignedCertificate.loadOrCreate()
            guard let secIdentity = sec_identity_create(identity.identity) else {
                throw NSError(
                    domain: "StashWebDAV",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Unable to create TLS identity."]
                )
            }
            let tlsOptions = NWProtocolTLS.Options()
            sec_protocol_options_set_local_identity(tlsOptions.securityProtocolOptions, secIdentity)
            sec_protocol_options_set_min_tls_protocol_version(tlsOptions.securityProtocolOptions, .TLSv12)

            let parameters = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
            parameters.allowLocalEndpointReuse = true
            guard let port = NWEndpoint.Port(rawValue: Self.port) else {
                throw NSError(
                    domain: "StashWebDAV",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Invalid server port."]
                )
            }
            let listener = try NWListener(using: parameters, on: port)
            prepareTemporaryDirectory()

            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    DispatchQueue.main.async {
                        self.isRunning = true
                        self.statusMessage = "Waiting for connections"
                        self.errorMessage = nil
                        UIApplication.shared.isIdleTimerDisabled = true
                    }
                case .waiting(let error):
                    DispatchQueue.main.async {
                        self.statusMessage = "Waiting for network"
                        self.errorMessage = error.localizedDescription
                    }
                case .failed(let error):
                    DispatchQueue.main.async {
                        self.isRunning = false
                        self.statusMessage = "Failed"
                        self.errorMessage = error.localizedDescription
                        self.isEnabled = false
                        UserDefaults.standard.set(false, forKey: Self.enabledKey)
                        UIApplication.shared.isIdleTimerDisabled = false
                    }
                    self.queue.async { [weak self] in
                        self?.closeAllConnections()
                    }
                case .cancelled:
                    DispatchQueue.main.async {
                        if self.isRunning {
                            self.isRunning = false
                            self.statusMessage = self.isEnabled ? "Paused" : "Off"
                        }
                    }
                default:
                    break
                }
            }
            self.listener = listener
            certificateFingerprint = identity.fingerprint
            statusMessage = "Starting…"
            errorMessage = nil
            isRunning = true
            listener.start(queue: queue)
        } catch {
            isRunning = false
            statusMessage = "Failed"
            errorMessage = error.localizedDescription
            isEnabled = false
            UserDefaults.standard.set(false, forKey: Self.enabledKey)
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    func stop(keepingEnabled: Bool = false) {
        listener?.cancel()
        listener = nil
        queue.async { [weak self] in
            self?.closeAllConnections()
        }
        isRunning = false
        statusMessage = keepingEnabled ? "Paused" : "Off"
        UIApplication.shared.isIdleTimerDisabled = false
        if !keepingEnabled {
            isEnabled = false
        }
    }

    private func prepareTemporaryDirectory() {
        guard let temp = temporaryDirectoryURL else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: temp, withIntermediateDirectories: true)
        if let existing = try? fm.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil) {
            for url in existing {
                try? fm.removeItem(at: url)
            }
        }
    }

    private func accept(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        let handler = WebDAVConnection(connection: connection, server: self, queue: queue)
        connections[key] = handler
        handler.onClose = { [weak self] in
            self?.connections.removeValue(forKey: key)
        }
        handler.start()
    }

    private func closeAllConnections() {
        let handlers = Array(connections.values)
        connections.removeAll()
        for handler in handlers {
            handler.cancel()
        }
    }

    func notifyFolderChanged() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .stashTransferFolderChanged, object: nil)
        }
    }

    // MARK: - Recent transfers

    func beginUpload(relativePath: String, filename: String, totalBytes: Int64?) -> UUID {
        let record = TransferRecord(
            id: UUID(),
            filename: filename,
            relativePath: relativePath,
            totalBytes: totalBytes,
            transferredBytes: 0,
            state: .uploading,
            date: Date()
        )
        DispatchQueue.main.async {
            self.transfers.insert(record, at: 0)
        }
        return record.id
    }

    func updateUploadProgress(id: UUID, bytes: Int64) {
        DispatchQueue.main.async {
            guard let index = self.transfers.firstIndex(where: { $0.id == id }),
                  self.transfers[index].state == .uploading else { return }
            if let total = self.transfers[index].totalBytes {
                self.transfers[index].transferredBytes = min(max(bytes, 0), total)
            } else {
                self.transfers[index].transferredBytes = max(bytes, 0)
            }
        }
    }

    func finishUpload(id: UUID, success: Bool) {
        DispatchQueue.main.async {
            guard let index = self.transfers.firstIndex(where: { $0.id == id }) else { return }
            self.transfers[index].state = success ? .completed : .failed
            if success, let total = self.transfers[index].totalBytes {
                self.transfers[index].transferredBytes = total
            }
            self.persistRecentTransfers()
        }
    }

    func cancelUpload(id: UUID) {
        DispatchQueue.main.async {
            guard let index = self.transfers.firstIndex(where: { $0.id == id }),
                  self.transfers[index].state == .uploading else { return }
            self.transfers[index].state = .cancelled
            self.persistRecentTransfers()
        }
    }

    private func persistRecentTransfers() {
        let finished = transfers.filter { $0.state != .uploading }.prefix(50)
        guard let data = try? JSONEncoder().encode(Array(finished)) else { return }
        UserDefaults.standard.set(data, forKey: Self.transfersKey)
    }

    private static func loadRecentTransfers() -> [TransferRecord] {
        guard let data = UserDefaults.standard.data(forKey: Self.transfersKey),
              let decoded = try? JSONDecoder().decode([TransferRecord].self, from: data) else {
            return []
        }
        return decoded.filter { $0.state != .uploading }
    }
}
