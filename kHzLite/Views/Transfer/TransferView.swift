import Darwin
import SwiftUI
import UIKit

struct TransferView: View {
    @State private var server = LocalWebDAVServer.shared
    @State private var username = ""
    @State private var password = ""
    @State private var savedConfirmation = false
    @State private var ipAddress: String?

    @Environment(\.scenePhase) private var scenePhase

    private var deviceIconName: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
    }

    private var machineIdentifier: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafePointer(to: &systemInfo.machine) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: systemInfo.machine)) {
                String(cString: $0)
            }
        }
    }

    private var serverURL: String? {
        guard let ipAddress, !ipAddress.isEmpty else { return nil }
        return "https://\(ipAddress):\(LocalWebDAVServer.port)"
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenTitle(text: "Transfer")

                    deviceCard
                    serverCard
                    credentialsCard

                    Text("Connect from Finder with Go → Connect to Server (⌘K), Windows Explorer’s Map Network Drive, or any WebDAV client. The server is available while Stash is open on the same Wi-Fi network.")
                        .font(Theme.font(13, weight: .regular))
                        .foregroundStyle(Theme.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Theme.horizontalPadding)
                        .padding(.top, 2)
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .floatingBarInset()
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

    private var deviceCard: some View {
        HStack(alignment: .center, spacing: 16) {
            Image(systemName: deviceIconName)
                .font(.system(size: 54, weight: .regular))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Theme.accent)
                .frame(width: 78, height: 78)

            VStack(alignment: .leading, spacing: 4) {
                Text(UIDevice.current.name)
                    .font(Theme.font(20, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text("\(UIDevice.current.model) · \(machineIdentifier)")
                    .font(Theme.font(14, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)

                Text("\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                    .font(Theme.font(14, weight: .regular))
                    .foregroundStyle(Theme.secondaryText)
            }

            Spacer(minLength: 0)
        }
        .padding(18)
        .contentCard()
        .padding(.horizontal, Theme.horizontalPadding)
    }

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "server.rack")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 40, height: 40)
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Local Server")
                        .font(Theme.font(17, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(server.statusMessage)
                        .font(Theme.font(13, weight: .regular))
                        .foregroundStyle(Theme.secondaryText)
                }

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
                    .font(Theme.font(13, weight: .medium))
                    .foregroundStyle(Color.red.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().overlay(Theme.separator)

            VStack(alignment: .leading, spacing: 6) {
                Text("Server Address")
                    .font(Theme.font(12, weight: .semibold))
                    .foregroundStyle(Theme.tertiaryText)
                    .textCase(.uppercase)
                    .tracking(0.4)

                if let serverURL {
                    HStack(spacing: 10) {
                        Text(serverURL)
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Spacer(minLength: 0)
                        Button {
                            UIPasteboard.general.string = serverURL
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 34, height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(TapOnlyButtonStyle())
                        .accessibilityLabel("Copy server address")
                    }
                } else {
                    Text("Connect this device and your computer to the same Wi-Fi network to see the server address.")
                        .font(Theme.font(14, weight: .regular))
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let fingerprint = server.certificateFingerprint {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Certificate Fingerprint (SHA-256)")
                        .font(Theme.font(12, weight: .semibold))
                        .foregroundStyle(Theme.tertiaryText)
                        .textCase(.uppercase)
                        .tracking(0.4)
                    Text(fingerprint)
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(Theme.secondaryText)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(18)
        .contentCard()
        .padding(.horizontal, Theme.horizontalPadding)
    }

    private var credentialsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Server Credentials")
                .font(Theme.font(17, weight: .semibold))
                .foregroundStyle(.primary)

            VStack(alignment: .leading, spacing: 8) {
                Text("Username")
                    .font(Theme.font(12, weight: .semibold))
                    .foregroundStyle(Theme.tertiaryText)
                TextField("Username", text: $username)
                    .font(Theme.font(15, weight: .regular))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .frame(height: 42)
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Password")
                    .font(Theme.font(12, weight: .semibold))
                    .foregroundStyle(Theme.tertiaryText)
                SecureField("Password", text: $password)
                    .font(Theme.font(15, weight: .regular))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .frame(height: 42)
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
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
                        .font(Theme.font(15, weight: .semibold))
                        .padding(.horizontal, 18)
                        .frame(height: 40)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)

                if savedConfirmation {
                    Text("Saved")
                        .font(Theme.font(14, weight: .medium))
                        .foregroundStyle(Color(hex: "58D477"))
                        .transition(.opacity)
                }
            }
        }
        .padding(18)
        .contentCard()
        .padding(.horizontal, Theme.horizontalPadding)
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
