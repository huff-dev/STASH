import Darwin
import SwiftUI
import UIKit

struct TransferView: View {
    @State private var server = LocalWebDAVServer.shared
    @State private var username = ""
    @State private var password = ""
    @State private var savedConfirmation = false
    @State private var ipAddress: String?
    @State private var showsCompactTitle = false
    @State private var copiedAddress = false
    @State private var copyConfirmationToken = 0
    @State private var showsSources = false

    @Environment(\.scenePhase) private var scenePhase
    @Environment(LibraryStore.self) private var library

    private var serverURL: String? {
        guard let ipAddress, !ipAddress.isEmpty else { return nil }
        return "https://\(ipAddress):\(LocalWebDAVServer.port)"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenTitle(text: "Transfer")
                        .collapsingLargeTitle(showsCompactTitle)

                    Text("Transfer songs and folders wirelessly from your laptop to Stash over the same Wi-Fi network.")
                        .font(Theme.font(12, weight: .regular))
                        .foregroundStyle(Theme.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Theme.horizontalPadding)
                        .padding(.bottom, 18)

                    serverSection

                    recentTransfersSection
                        .padding(.top, 28)

                    instructionsFooter
                        .padding(.top, 24)
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .floatingBarInset()
            .safeAreaInset(edge: .top, spacing: 0) {
                LibraryHeaderBar(
                    title: "Transfer",
                    showsCompactTitle: showsCompactTitle,
                    showsSources: $showsSources
                )
                .frame(maxWidth: .infinity)
                .collapsedHeaderBackground(showsCompactTitle)
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                let collapsed = offset > 44
                if collapsed != showsCompactTitle {
                    showsCompactTitle = collapsed
                }
            }

            LibrarySourcesMenuOverlay(isPresented: $showsSources)
        }
        .onAppear {
            refreshNetworkInfo()
            server.activateIfNeeded()
            loadCredentialsIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshNetworkInfo()
                server.activateIfNeeded()
            }
        }
        .onChange(of: server.isRunning) { _, _ in
            refreshNetworkInfo()
        }
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading("Local Server")

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Text(server.statusMessage)
                        .font(Theme.font(15, weight: .semibold))
                        .foregroundStyle(.primary)

                    Spacer(minLength: 8)

                    Toggle(
                        "Local Server",
                        isOn: Binding(
                            get: { server.isEnabled },
                            set: { server.setEnabled($0) }
                        )
                    )
                    .labelsHidden()
                    .tint(Color(hex: "58D477"))
                }

                if let errorMessage = server.errorMessage, !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(Color.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider().overlay(Theme.separator)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Server Address")
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)

                    if let serverURL {
                        HStack(spacing: 10) {
                            Text(serverURL)
                                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Spacer(minLength: 0)
                            Button {
                                UIPasteboard.general.string = serverURL
                                copiedAddress = true
                                copyConfirmationToken += 1
                                let token = copyConfirmationToken
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                                    if copyConfirmationToken == token {
                                        copiedAddress = false
                                    }
                                }
                            } label: {
                                Image(systemName: copiedAddress ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(copiedAddress ? Color(hex: "58D477") : Theme.accent)
                                    .contentTransition(.symbolEffect(.replace))
                                    .symbolEffect(.bounce, value: copiedAddress)
                                    .frame(width: 34, height: 34)
                                    .contentShape(Rectangle())
                                    .animation(.snappy(duration: 0.25), value: copiedAddress)
                            }
                            .buttonStyle(TapOnlyButtonStyle())
                            .accessibilityLabel(copiedAddress ? "Copied server address" : "Copy server address")
                        }
                    } else {
                        Text("Connect this device and your computer to the same Wi-Fi network to see the server address.")
                            .font(Theme.font(13, weight: .regular))
                            .foregroundStyle(Theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Divider().overlay(Theme.separator)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Server Credentials")
                        .font(Theme.font(15, weight: .semibold))
                        .foregroundStyle(.primary)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Username")
                            .font(Theme.font(12, weight: .medium))
                            .foregroundStyle(Theme.secondaryText)
                        TextField("Username", text: $username)
                            .font(Theme.font(15, weight: .regular))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.vertical, 8)
                            .overlay(alignment: .bottom) {
                                Divider().overlay(Theme.separator)
                            }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Password")
                            .font(Theme.font(12, weight: .medium))
                            .foregroundStyle(Theme.secondaryText)
                        TextField("Password", text: $password)
                            .font(Theme.font(15, weight: .regular))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.vertical, 8)
                            .overlay(alignment: .bottom) {
                                Divider().overlay(Theme.separator)
                            }
                    }

                    HStack(spacing: 12) {
                        Button {
                            if server.updateCredentials(username: username, password: password) {
                                savedConfirmation = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                                    savedConfirmation = false
                                }
                            }
                        } label: {
                            Text("Save Credentials")
                                .font(Theme.font(14, weight: .semibold))
                                .padding(.horizontal, 18)
                                .frame(height: 38)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)

                        if savedConfirmation {
                            Text("Saved")
                                .font(Theme.font(12, weight: .medium))
                                .foregroundStyle(Theme.accent)
                                .transition(.opacity)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.horizontalPadding)
        }
    }

    private var recentTransfersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeading("Recent Transfers")

            if server.transfers.isEmpty {
                Text("Files uploaded to your Stash folder will appear here.")
                    .font(Theme.font(13, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Theme.horizontalPadding)
            } else {
                VStack(spacing: 0) {
                    ForEach(server.transfers) { transfer in
                        transferRow(transfer)
                            .padding(.horizontal, Theme.horizontalPadding)
                        if transfer.id != server.transfers.last?.id {
                            Divider()
                                .overlay(Theme.separator)
                                .padding(.leading, Theme.horizontalPadding + 54)
                        }
                    }
                }
            }
        }
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .font(Theme.font(18, weight: .semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, Theme.horizontalPadding)
    }

    private var instructionsFooter: some View {
        Text("Open the server address in a web browser on your laptop to upload songs or folders. You can also connect from Finder with Go → Connect to Server (⌘K), Windows Explorer’s Map Network Drive, or any WebDAV client. The server is available while Stash is open on the same Wi-Fi network.")
            .font(Theme.font(12, weight: .regular))
            .foregroundStyle(Theme.tertiaryText)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Theme.horizontalPadding)
    }

    private func transferRow(_ transfer: TransferRecord) -> some View {
        let ext = transfer.filename.split(separator: ".").last.map { String($0).lowercased() } ?? ""
        let audioExtensions: Set<String> = ["mp3", "m4a", "m4b", "aac", "wav", "aiff", "aif", "flac", "caf"]
        let isAudio = audioExtensions.contains(ext)
        let tint: Color
        switch transfer.state {
        case .uploading: tint = Theme.accent
        case .completed: tint = Theme.accent
        case .failed: tint = Color.red
        case .cancelled: tint = Theme.secondaryText
        }

        return HStack(alignment: .top, spacing: 12) {
            if let artworkSong = artworkSong(for: transfer) {
                ArtworkView(
                    item: nil,
                    cornerRadius: 9,
                    pixelSize: 120,
                    localArtworkData: artworkSong.localArtworkData,
                    localID: artworkSong.id,
                    localArtworkURL: artworkSong.localArtworkFileURL
                )
                .frame(width: 42, height: 42)
            } else {
                Image(systemName: isAudio ? "music.note" : "doc")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 42, height: 42)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(transfer.filename)
                        .font(Theme.font(14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Text(transferStateLabel(transfer))
                        .font(Theme.font(11, weight: .semibold))
                        .foregroundStyle(tint)
                }

                if let progress = transfer.progress {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(tint)
                } else if transfer.state == .uploading {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(tint)
                } else {
                    ProgressView(value: transfer.state == .completed ? 1 : 0, total: 1)
                        .progressViewStyle(.linear)
                        .tint(tint)
                }

                Text(transferSubtitle(transfer))
                    .font(Theme.font(11, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 10)
    }

    private func artworkSong(for transfer: TransferRecord) -> Song? {
        let ext = transfer.filename.split(separator: ".").last.map { String($0).lowercased() } ?? ""
        let audioExtensions: Set<String> = ["mp3", "m4a", "m4b", "aac", "wav", "aiff", "aif", "flac", "caf"]
        guard audioExtensions.contains(ext),
              let rootURL = LocalWebDAVServer.shared.rootURL else { return nil }
        let relativePath = transfer.relativePath.hasPrefix("/")
            ? String(transfer.relativePath.dropFirst())
            : transfer.relativePath
        let fileURL = rootURL.appendingPathComponent(relativePath).standardizedFileURL
        return library.songs.first { song in
            guard song.source == .folder,
                  song.localArtworkFileURL != nil || song.localArtworkData != nil,
                  let songURL = song.fileURL?.standardizedFileURL else { return false }
            return songURL.path == fileURL.path
        }
    }

    private func transferStateLabel(_ transfer: TransferRecord) -> String {
        switch transfer.state {
        case .uploading:
            if let progress = transfer.progress {
                return "\(Int((progress * 100).rounded()))%"
            }
            return "Uploading"
        case .completed:
            return "Completed"
        case .failed:
            return "Failed"
        case .cancelled:
            return "Cancelled"
        }
    }

    private func transferSubtitle(_ transfer: TransferRecord) -> String {
        let received = byteText(transfer.transferredBytes)
        switch transfer.state {
        case .uploading:
            if let total = transfer.totalBytes, total > 0 {
                return "\(received) of \(byteText(total))"
            }
            return "\(received) uploaded"
        case .completed:
            if let total = transfer.totalBytes {
                return "\(byteText(total)) saved to Stash"
            }
            return "Saved to Stash"
        case .failed:
            return "Upload failed"
        case .cancelled:
            return "Upload cancelled"
        }
    }

    private func byteText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func loadCredentialsIfNeeded() {
        if username.isEmpty {
            username = server.username
        }
        if password.isEmpty {
            password = server.password
        }
    }

    private func refreshNetworkInfo() {
        ipAddress = Self.localWiFiIPv4Address()
    }

    private static func localWiFiIPv4Address() -> String? {
        var candidates: [(interface: String, address: String)] = []
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = current {
            defer { current = entry.pointee.ifa_next }
            guard let address = entry.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                address,
                socklen_t(address.pointee.sa_len),
                &host,
                socklen_t(host.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard result == 0 else { continue }
            let ip = String(cString: host)
            guard ip != "127.0.0.1", !ip.hasPrefix("169.254.") else { continue }
            let interface = String(cString: entry.pointee.ifa_name)
            candidates.append((interface, ip))
        }
        if let wifi = candidates.first(where: { $0.interface == "en0" }) {
            return wifi.address
        }
        return candidates.first?.address
    }
}
