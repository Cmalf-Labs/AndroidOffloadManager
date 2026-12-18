import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var root: RootState
    @ObservedObject var updater: UpdateChecker
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 10)

            Picker("", selection: $tab) {
                Text(root.l.about).tag(0)
                Text(root.l.updates).tag(1)
                Text(root.l.donate).tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 18).padding(.bottom, 14)

            Divider()

            ScrollView {
                Group {
                    switch tab {
                    case 1: updatesTab
                    case 2: donateTab
                    default: aboutTab
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity)
            }

            Divider()
            Text(root.l.footer)
                .font(.caption).foregroundStyle(.secondary)
                .padding(.vertical, 10)
        }
        .frame(width: 560, height: 640)
        .background(GlossyBackground())
    }

    // MARK: Updates
    private var updatesTab: some View {
        VStack(spacing: 16) {
            glassCard {
                VStack(spacing: 12) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(LinearGradient(colors: [.blue, .teal],
                                                        startPoint: .topLeading,
                                                        endPoint: .bottomTrailing))
                    Text(root.l.versionLine).font(.headline)
                    updateSection
                }
                .frame(maxWidth: .infinity)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var updateSection: some View {
        switch updater.state {
        case .idle:
            Button(root.l.checkUpdate) { updater.check() }
                .buttonStyle(.borderedProminent)
        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(root.l.checkingUpdate).foregroundStyle(.secondary)
            }
        case .upToDate:
            VStack(spacing: 10) {
                Label(root.l.upToDate, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Button(root.l.checkUpdate) { updater.check() }
            }
        case .available(let version, let notes, let url):
            VStack(spacing: 10) {
                Text(root.l.updateAvailable(version)).bold()
                if !notes.isEmpty {
                    ScrollView {
                        Text(notes).font(.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 140)
                }
                Button(root.l.downloadInstall) { updater.downloadAndInstall(from: url, version: version) }
                    .buttonStyle(.borderedProminent)
            }
        case .downloading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(root.l.downloading).foregroundStyle(.secondary)
            }
        case .failed(let msg):
            VStack(spacing: 10) {
                Text(root.l.updateFailed(msg))
                    .font(.callout).foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                Button(root.l.checkUpdate) { updater.check() }
            }
        }
    }

    // MARK: About
    private var aboutTab: some View {
        VStack(spacing: 16) {
            if let icon = resourceImage("app-icon") {
                Image(nsImage: icon).resizable().scaledToFit()
                    .frame(width: 96, height: 96)
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
            }
            VStack(spacing: 4) {
                Text(root.l.aboutTitle)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Text(root.l.versionLine).foregroundStyle(.secondary)
            }
            Text(root.l.aboutBody)
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary.opacity(0.9))
                .frame(maxWidth: 460)

            glassCard {
                VStack(spacing: 8) {
                    Text(root.l.openSourceNote)
                        .font(.callout).foregroundStyle(.secondary)
                    Link(destination: URL(string: "https://github.com/Cmalf-Labs/AndroidOffloadManager")!) {
                        Label("github.com/Cmalf-Labs/AndroidOffloadManager",
                              systemImage: "link")
                    }
                }
                .frame(maxWidth: .infinity)
            }

            glassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(root.l.contributors).font(.headline)
                    contributorRow(icon: "person.crop.circle.fill", color: .blue,
                                   role: root.l.creator)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(spacing: 2) {
                Text(root.l.systemInfo).font(.caption).foregroundStyle(.secondary)
                Text(ProcessInfo.processInfo.operatingSystemVersionString)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }


    // MARK: Donate
    private var donateTab: some View {
        VStack(spacing: 16) {
            glassCard {
                VStack(spacing: 12) {
                    Text(root.l.donateTitle).font(.headline)
                    Text(root.l.donateBody)
                        .font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    HStack(alignment: .top, spacing: 28) {
                        qrBlock(name: "qr_paypal", label: "PayPal")
                        qrBlock(name: "qr_binance", label: "Binance Pay")
                    }
                }
                .frame(maxWidth: .infinity)
            }

            Spacer()
        }
    }

    private func contributorRow(icon: String, color: Color, role: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color).font(.title3)
            VStack(alignment: .leading, spacing: 1) {
                Text(role).font(.caption).foregroundStyle(.secondary)
                Text("Cmalf").bold()
                Link("xcmalf@gmail.com",
                     destination: URL(string: "mailto:xcmalf@gmail.com")!)
                    .font(.callout)
            }
        }
    }

    private func qrBlock(name: String, label: String) -> some View {
        VStack(spacing: 8) {
            if let qr = resourceImage(name) {
                Image(nsImage: qr).resizable().scaledToFit()
                    .frame(width: 150, height: 150)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
            }
            Text(label).font(.callout).bold()
        }
    }

    private func glassCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(.ultraThinMaterial)
                    .overlay(RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.primary.opacity(0.10), lineWidth: 1))
                    .shadow(color: .black.opacity(0.22), radius: 10, y: 5)
            )
    }

    private func resourceImage(_ name: String) -> NSImage? {
        if let url = Bundle.main.url(forResource: name, withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        let exeDir = Bundle.main.executableURL?.deletingLastPathComponent()
        let candidates = [
            exeDir?.appendingPathComponent("AndroidOffloadManager_AndroidOffloadManager.bundle/Contents/Resources/\(name).png"),
            exeDir?.appendingPathComponent("AndroidOffloadManager_AndroidOffloadManager.bundle/\(name).png"),
            exeDir?.appendingPathComponent("\(name).png"),
        ]
        for case let url? in candidates {
            if let image = NSImage(contentsOf: url) { return image }
        }
        return nil
    }
}

/// Latar mengikuti sistem (Light/Dark)
struct GlossyBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(colors: [Color.teal.opacity(scheme == .dark ? 0.16 : 0.10),
                                    Color.blue.opacity(scheme == .dark ? 0.12 : 0.07),
                                    .clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .ignoresSafeArea()
    }
}


struct AppIconView: View {
    var size: CGFloat = 22
    var body: some View {
        if let icon = Self.load() {
            Image(nsImage: icon).resizable().scaledToFit()
                .frame(width: size, height: size)
        }
    }
    private static let cached: NSImage? = loadFromDisk()
    private static func load() -> NSImage? { cached }
    private static func loadFromDisk() -> NSImage? {
        if let url = Bundle.main.url(forResource: "app-icon", withExtension: "png"),
           let image = NSImage(contentsOf: url) { return image }
        let exeDir = Bundle.main.executableURL?.deletingLastPathComponent()
        let candidates = [
            exeDir?.appendingPathComponent("AndroidOffloadManager_AndroidOffloadManager.bundle/Contents/Resources/app-icon.png"),
            exeDir?.appendingPathComponent("AndroidOffloadManager_AndroidOffloadManager.bundle/app-icon.png"),
        ]
        for case let url? in candidates {
            if let image = NSImage(contentsOf: url) { return image }
        }
        return nil
    }
}
