import Foundation
import AppKit

/// Cek pembaruan dari GitHub Releases Cmalf-Labs/AndroidOffloadManager.
/// Rilis memakai tag versi (v1.0.0) dan asset AndroidOffloadManager.zip.
final class UpdateChecker: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, notes: String, downloadURL: URL)
        case downloading
        case failed(String)
    }

    @Published var state: State = .idle

    init() {
        // H6: backup .old hanya dibersihkan setelah app (versi baru)
        // terbukti berhasil jalan sampai launch berikutnya.
        let app = Bundle.main.bundleURL
        if app.pathExtension == "app" {
            let backup = app.deletingLastPathComponent()
                .appendingPathComponent(app.lastPathComponent + ".old")
            try? FileManager.default.removeItem(at: backup)
        }
    }

    private let repo = "Cmalf-Labs/AndroidOffloadManager"
    /// Format rilis yang diterima updater, urutan prioritas.
    private let assetNames = ["AndroidOffloadManager.zip", "AndroidOffloadManager.dmg"]

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    func check() {
        state = .checking
        let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    self.state = .failed(error.localizedDescription)
                    return
                }
                guard let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String else {
                    self.state = .failed(L10n.current.updateBadResponse)
                    return
                }
                let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                guard self.isNewer(latest, than: self.currentVersion) else {
                    self.state = .upToDate
                    return
                }
                // H5: hanya nama asset persis, tanpa fallback zip/dmg apa pun.
                let assets = json["assets"] as? [[String: Any]] ?? []
                var asset: [String: Any]?
                for name in self.assetNames {
                    asset = assets.first { ($0["name"] as? String) == name }
                    if asset != nil { break }
                }
                guard let link = asset?["browser_download_url"] as? String,
                      let downloadURL = URL(string: link),
                      Self.isTrustedDownloadURL(downloadURL) else {
                    self.state = .failed(L10n.current.updateAssetMissing(tag))
                    return
                }
                self.state = .available(version: latest,
                                        notes: json["body"] as? String ?? "",
                                        downloadURL: downloadURL)
            }
        }.resume()
    }

    private func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Unduh zip rilis, ekstrak, ganti .app yang berjalan, lalu relaunch.
    static func isTrustedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return host == "github.com" || host.hasSuffix(".githubusercontent.com")
    }

    func downloadAndInstall(from url: URL, version: String) {
        guard Self.isTrustedDownloadURL(url) else {
            state = .failed(L10n.current.updateBadURL)
            return
        }
        state = .downloading
        URLSession.shared.downloadTask(with: url) { [weak self] tempURL, _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    self.state = .failed(error.localizedDescription)
                    return
                }
                guard let tempURL else {
                    self.state = .failed(L10n.current.updateDownloadFailed)
                    return
                }
                let ext = url.pathExtension.isEmpty ? "zip" : url.pathExtension
                let zipCopy = FileManager.default.temporaryDirectory
                    .appendingPathComponent("AOM-Update-\(UUID().uuidString).\(ext)")
                do {
                    try FileManager.default.copyItem(at: tempURL, to: zipCopy)
                } catch {
                    self.state = .failed(error.localizedDescription)
                    return
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        try self.install(zipAt: zipCopy, expectedVersion: version)
                    } catch {
                        DispatchQueue.main.async {
                            self.state = .failed(error.localizedDescription)
                        }
                    }
                    try? FileManager.default.removeItem(at: zipCopy)
                }
            }
        }.resume()
    }

    /// Mount DMG tanpa membuka Finder, salin isinya, lalu unmount.
    private func extractDMG(at dmgURL: URL, into work: URL) throws {
        let attach = Process()
        attach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        attach.arguments = ["attach", dmgURL.path, "-nobrowse", "-readonly", "-plist"]
        let pipe = Pipe()
        attach.standardOutput = pipe
        try attach.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        attach.waitUntilExit()
        guard attach.terminationStatus == 0,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let mountPoint = entities.compactMap({ $0["mount-point"] as? String }).first else {
            throw NSError(domain: "Update", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: L10n.current.updateMountFailed])
        }
        defer {
            let detach = Process()
            detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            detach.arguments = ["detach", mountPoint, "-quiet"]
            try? detach.run()
            detach.waitUntilExit()
        }
        let fm = FileManager.default
        // H5: hanya app bernama persis, bukan .app apa pun di DMG.
        let item = "Android Offload Manager.app"
        let source = mountPoint + "/" + item
        guard fm.fileExists(atPath: source) else {
            throw NSError(domain: "Update", code: 4,
                          userInfo: [NSLocalizedDescriptionKey: L10n.current.updateAppNotFound])
        }
        try fm.copyItem(atPath: source, toPath: work.appendingPathComponent(item).path)
    }

    private func install(zipAt zipURL: URL, expectedVersion: String) throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("AOM-Update-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        if zipURL.pathExtension.lowercased() == "dmg" {
            try extractDMG(at: zipURL, into: work)
        } else {
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zipURL.path, work.path]
            try unzip.run()
            unzip.waitUntilExit()
            guard unzip.terminationStatus == 0 else {
                throw NSError(domain: "Update", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: L10n.current.updateExtractFailed])
            }
        }

        var newApp: URL?
        if let enumerator = fm.enumerator(at: work, includingPropertiesForKeys: [.isSymbolicLinkKey]) {
            for case let url as URL in enumerator
            where url.lastPathComponent == "Android Offload Manager.app" {
                newApp = url
                break
            }
        }
        guard let newApp else {
            throw NSError(domain: "Update", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: L10n.current.updateAppNotFound])
        }
        // H5: verifikasi identitas, versi, arsitektur, codesign, tanpa symlink.
        try verify(appAt: newApp, expectedVersion: expectedVersion)

        let currentApp = Bundle.main.bundleURL
        guard currentApp.pathExtension == "app" else {
            // Jalan dari Xcode: cukup buka folder hasil unduhan.
            DispatchQueue.main.async {
                NSWorkspace.shared.open(work)
                self.state = .idle
            }
            Thread.sleep(forTimeInterval: 2)
            return
        }

        // H6: salin ke staging di volume yang sama, verifikasi ulang,
        // baru tukar. Backup .old dipertahankan sampai launch berikutnya.
        let parent = currentApp.deletingLastPathComponent()
        let staged = parent.appendingPathComponent(
            ".Android Offload Manager-staged-\(UUID().uuidString).app")
        defer { try? fm.removeItem(at: staged) }
        try fm.copyItem(at: newApp, to: staged)
        try verify(appAt: staged, expectedVersion: expectedVersion)
        let backup = parent.appendingPathComponent(currentApp.lastPathComponent + ".old")
        try? fm.removeItem(at: backup)
        try fm.moveItem(at: currentApp, to: backup)
        do {
            try fm.moveItem(at: staged, to: currentApp)
        } catch {
            try? fm.moveItem(at: backup, to: currentApp)
            throw error
        }

        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "sleep 1; open \"$1\"", "_", currentApp.path]
        try relaunch.run()
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    /// H5: bundle ID, versi, executable x86_64, codesign valid, tanpa symlink.
    private func verify(appAt app: URL, expectedVersion: String) throws {
        let fm = FileManager.default
        func fail() -> NSError {
            NSError(domain: "Update", code: 5,
                    userInfo: [NSLocalizedDescriptionKey: L10n.current.updateVerifyFailed])
        }
        if (try? app.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
            throw fail()
        }
        if let enumerator = fm.enumerator(at: app, includingPropertiesForKeys: [.isSymbolicLinkKey]) {
            for case let url as URL in enumerator {
                if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
                    throw fail()
                }
            }
        }
        let plistURL = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["CFBundleIdentifier"] as? String == "com.cmalf.AndroidOffloadManager",
              plist["CFBundleShortVersionString"] as? String == expectedVersion,
              let exeName = plist["CFBundleExecutable"] as? String else {
            throw fail()
        }
        let exe = app.appendingPathComponent("Contents/MacOS/" + exeName)
        guard fm.isExecutableFile(atPath: exe.path) else { throw fail() }

        func run(_ path: String, _ args: [String]) -> (Int32, String) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: path)
            proc.arguments = args
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe
            do { try proc.run() } catch { return (-1, "") }
            let out = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return (proc.terminationStatus, String(data: out, encoding: .utf8) ?? "")
        }
        let (fileStatus, fileOut) = run("/usr/bin/file", [exe.path])
        guard fileStatus == 0, fileOut.contains("x86_64") else { throw fail() }
        let (signStatus, _) = run("/usr/bin/codesign",
                                  ["--verify", "--deep", "--strict", app.path])
        guard signStatus == 0 else { throw fail() }
    }
}
