import Foundation
import SwiftUI

@MainActor
final class Session: ObservableObject, Identifiable {
    let id = UUID()
    let slot: Int
    let device = MTPDevice()
    init(slot: Int) { self.slot = slot; transfer.device = device }
    @Published var info: MTPDevice.Info?
    @Published var statusText = L10n.current.notConnected
    @Published var isBusy = false
    @Published var log: [String] = []
    /// Generasi sesi: naik setiap connect/disconnect. Object ID hanya
    /// berlaku untuk generasi saat ia dikumpulkan (H1).
    private(set) var generation = 0

    /// M13: log dibatasi 500 baris terakhir.
    func appendLog(_ line: String) {
        log.append(line)
        if log.count > 500 { log.removeFirst(log.count - 500) }
    }
    /// Seleksi persisten lintas folder: objectID -> (entry, prefix path relatif)
    @Published var selection: [UInt32: (entry: MTPDevice.Entry, prefix: String)] = [:]
    var selectedIDs: Set<UInt32> { Set(selection.keys) }
    @Published var destination: URL?
    @Published var deleteAfterCopy = false
    let transfer = TransferManager()

    var selectedEntries: [MTPDevice.Entry] { selection.values.map(\.entry) }
    var selectedSize: UInt64 { selectedEntries.filter { !$0.isFolder }.reduce(0) { $0 + $1.size } }

    func toggleSelection(_ entry: MTPDevice.Entry, on: Bool) {
        if on {
            let parts = pathStack.map { MTPDevice.safeComponent($0.name) }
                + [MTPDevice.safeComponent(entry.name)]
            selection[entry.id] = (entry, parts.joined(separator: "/"))
        } else {
            selection.removeValue(forKey: entry.id)
        }
    }

    /// Scan seleksi jadi daftar file final. Dipanggil sebelum konfirmasi
    /// supaya jumlah file & total ukuran yang tampil adalah angka asli.
    func scanSelection() async -> (files: [MTPDevice.CollectedFile], folders: [MTPDevice.Entry], scanOK: Bool) {
        guard let storageID = device.firstStorageID else { return ([], [], false) }
        var collected: [MTPDevice.CollectedFile] = []
        var folders: [MTPDevice.Entry] = []
        var scanOK = true
        for (entry, prefix) in selection.values {
            if entry.isFolder {
                let (files, subfolders, _, ok) = await withCheckedContinuation { cont in
                    device.collectFiles(storageID: storageID, folder: entry,
                                                  prefix: prefix) { cont.resume(returning: ($0, $1, $2, $3)) }
                }
                if !ok { scanOK = false }
                collected.append(contentsOf: files)
                folders.append(contentsOf: subfolders)
                appendLog(L10n.current.folderQueued(entry.name, files.count))
            } else {
                collected.append(.init(entry: entry, relativePath: prefix))
            }
        }
        var seenIDs = Set<UInt32>()
        collected = collected.filter { seenIDs.insert($0.entry.id).inserted }
        var seenFolders = Set<UInt32>()
        folders = folders.filter { seenFolders.insert($0.id).inserted }
        return (collected, folders, scanOK)
    }

    func startTransfer(collected: [MTPDevice.CollectedFile], folders: [MTPDevice.Entry]) {
        guard let destination, !collected.isEmpty else { return }
        let mode: TransferManager.Mode = deleteAfterCopy ? .copyAndDelete : .copyOnly
        let gen = generation
        Task {
            let succeeded = await transfer.run(
                collected: collected, folders: folders, destination: destination, mode: mode,
                isSessionValid: { [weak self] in self?.generation == gen }
            ) { [weak self] line in
                self?.appendLog(line)
            }
            // M9: hanya item sukses yang dibersihkan dari seleksi.
            for id in succeeded { self.selection.removeValue(forKey: id) }
            if deleteAfterCopy { self.loadFolder(parentID: self.pathStack.last?.id ?? 0xFFFF_FFFF) }
        }
    }

    // Browser
    @Published var entries: [MTPDevice.Entry] = []
    @Published var pathStack: [(id: UInt32, name: String)] = []
    var currentPath: String {
        pathStack.isEmpty ? "/" : "/" + pathStack.map(\.name).joined(separator: "/")
    }

    func connect(excluding: Set<String> = []) {
        guard !transfer.isRunning else { return }
        generation += 1
        let gen = generation
        isBusy = true
        statusText = L10n.current.searching
        device.connect(excluding: excluding) { [weak self] result in
            guard let self, self.generation == gen else { return }
            self.isBusy = false
            switch result {
            case .success(let info):
                self.info = info
                self.statusText = L10n.current.connectedTo(info.name)
                self.appendLog(L10n.current.connected("\(info.manufacturer) \(info.model)", info.storageDescription))
                self.pathStack = []
                self.loadFolder(parentID: 0xFFFF_FFFF)
            case .failure(let error):
                self.info = nil
                self.statusText = error.localizedDescription
                self.appendLog(L10n.current.failed(error.localizedDescription))
            }
        }
    }

    func disconnect() {
        guard !transfer.isRunning else { return }
        generation += 1
        device.disconnect()
        info = nil
        entries = []
        pathStack = []
        statusText = L10n.current.disconnected
    }

    func openFolder(_ entry: MTPDevice.Entry) {
        guard entry.isFolder else { return }
        pathStack.append((entry.id, entry.name))
        loadFolder(parentID: entry.id)
    }

    func goUp() {
        guard !pathStack.isEmpty else { return }
        pathStack.removeLast()
        loadFolder(parentID: pathStack.last?.id ?? 0xFFFF_FFFF)
    }

    func goRoot() {
        pathStack = []
        loadFolder(parentID: 0xFFFF_FFFF)
    }

    func loadCurrentFolder() {
        loadFolder(parentID: pathStack.last?.id ?? 0xFFFF_FFFF)
    }

    private func loadFolder(parentID: UInt32) {
        guard let storageID = device.firstStorageID else { return }
        let gen = generation
        isBusy = true
        device.listFolder(storageID: storageID, parentID: parentID) { [weak self] result in
            guard let self, self.generation == gen else { return }
            self.isBusy = false
            switch result {
            case .success(let entries):
                self.entries = entries
            case .failure(let error):
                self.appendLog(L10n.current.readFolderFailed(error.localizedDescription))
            }
        }
    }
}


/// Dua sesi HP berdampingan untuk transfer antar-smartphone.
@MainActor
final class RootState: ObservableObject {
    @Published var sessions: [Session] = [Session(slot: 0), Session(slot: 1)]
    @Published var activeTab = 0
    enum Mode { case backup, phoneToPhone }
    @Published var mode: Mode?   // nil = layar pilihan mode
    @Published var lang: Lang = Lang(rawValue: UserDefaults.standard.string(forKey: "lang") ?? "id") ?? .id {
        didSet {
            UserDefaults.standard.set(lang.rawValue, forKey: "lang")
            // Status sesi yang belum terhubung ikut bahasa baru
            for s in sessions where s.info == nil {
                s.statusText = l.notConnected
            }
        }
    }
    var l: L10n { L10n(lang: lang) }
    @Published var detected = 0
    @Published var isSending = false

    /// Hubungkan sesi ini ke HP pertama yang belum dibuka sesi lain.
    func connectSession(_ session: Session) {
        let taken = Set(sessions.compactMap { $0 === session ? nil : $0.device.rawIdentity })
        session.connect(excluding: taken)
    }

    var l10n: L10n { L10n(lang: lang) }

    var anyTransferActive: Bool {
        isSending || sessions.contains { $0.transfer.isRunning }
    }

    func refreshDetected() {
        // M7: jangan deteksi raw device bersamaan dengan transfer/connect.
        guard !anyTransferActive, !sessions.contains(where: { $0.isBusy }) else { return }
        MTPDevice.detectedCount { [weak self] n in self?.detected = n }
    }

    /// Kirim seleksi sesi aktif ke folder yang sedang dibuka di sesi lain.
    func sendToOtherPhone() {
        guard !isSending else { return }
        let source = sessions[activeTab]
        let target = sessions[1 - activeTab]
        guard target.info != nil, let targetStorage = target.device.firstStorageID else {
            source.appendLog(L10n.current.targetNotConnected)
            return
        }
        guard !target.pathStack.isEmpty else {
            source.appendLog(L10n.current.openTargetFolderFirst)
            return
        }
        // Upload ke root: parent_id harus 0 (0xFFFFFFFF hanya untuk listing).
        let targetParent = target.pathStack.last?.id ?? 0
        isSending = true
        let sourceGen = source.generation
        let targetGen = target.generation
        Task {
            defer { isSending = false }
            let (collected, _, scanOK) = await source.scanSelection()
            guard scanOK else {
                source.appendLog(L10n.current.scanIncompleteBody)
                return
            }
            // M3: staging unik per pengiriman, selalu dibersihkan di akhir.
            let staging = FileManager.default.temporaryDirectory
                .appendingPathComponent("AOM-staging-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: staging) }
            var sentIDs: Set<UInt32> = []
            // Nama (huruf kecil) yang sudah ada/diklaim per folder penerima,
            // untuk rename otomatis tanpa menimpa (H2/H3 phone-to-phone).
            var takenByParent: [UInt32: Set<String>] = [:]
            var folderCache: [String: UInt32] = ["": targetParent]
            let targetDevice = target.device
            @MainActor func ensureFolder(_ relDir: String) async -> UInt32 {
                if let cached = folderCache[relDir] { return cached }
                let parent = (relDir as NSString).deletingLastPathComponent
                let parentID = await ensureFolder(parent == "." ? "" : parent)
                guard parentID != 0 else { folderCache[relDir] = 0; return 0 }
                let name = (relDir as NSString).lastPathComponent
                // Folder sudah ada di penerima? Pakai ulang, jangan buat lagi.
                let existing = await withCheckedContinuation { cont in
                    targetDevice.listFolder(storageID: targetStorage, parentID: parentID) { result in
                        cont.resume(returning: (try? result.get())?
                            .first { $0.isFolder && $0.name == name }?.id ?? 0)
                    }
                }
                if existing != 0 { folderCache[relDir] = existing; return existing }
                let id = await withCheckedContinuation { cont in
                    targetDevice.createFolder(name: name, parentID: parentID,
                                               storageID: targetStorage) { cont.resume(returning: $0) }
                }
                folderCache[relDir] = id
                return id
            }
            for item in collected {
                // H1: sesi sumber/penerima berubah di tengah jalan — berhenti.
                guard source.generation == sourceGen, target.generation == targetGen else {
                    source.appendLog(L10n.current.sessionChanged)
                    break
                }
                // File satuan mendarat langsung di folder tujuan;
                // isi folder mempertahankan struktur foldernya.
                let relDir = item.fromFolder
                    ? (item.relativePath as NSString).deletingLastPathComponent : ""
                let destParent = relDir.isEmpty || relDir == "."
                    ? targetParent : await ensureFolder(relDir)
                guard destParent != 0 else {
                    source.appendLog(L10n.current.sendFailed(item.entry.name, target.currentPath,
                                                              L10n.current.destFolderFailed))
                    continue
                }
                // Baca isi folder penerima sekali per folder. Bila gagal
                // dibaca, lewati item ini — jangan upload buta yang bisa
                // menimpa file penerima.
                if takenByParent[destParent] == nil {
                    let existing = await withCheckedContinuation { cont in
                        targetDevice.listFolder(storageID: targetStorage, parentID: destParent) { result in
                            cont.resume(returning: (try? result.get())?.map { $0.name.lowercased() })
                        }
                    }
                    guard let existing else {
                        source.appendLog(L10n.current.sendFailed(item.entry.name, target.currentPath,
                                                                  L10n.current.destCheckFailed))
                        continue
                    }
                    takenByParent[destParent] = Set(existing)
                }
                guard source.generation == sourceGen, target.generation == targetGen else {
                    source.appendLog(L10n.current.sessionChanged)
                    break
                }
                let finalName = TransferManager.uniqueFileName(
                    item.entry.name, taken: takenByParent[destParent] ?? [])
                if finalName != item.entry.name {
                    source.appendLog(L10n.current.renamedLog(item.entry.name, finalName))
                }
                // Klaim nama sebelum upload; bila upload gagal separuh,
                // nama ini tetap dianggap terpakai agar item berikutnya
                // tidak menimpa sisa upload itu.
                takenByParent[destParent, default: []].insert(finalName.lowercased())
                let local = staging.appendingPathComponent(
                    "\(item.entry.id)-" + MTPDevice.safeComponent(item.entry.name))
                let ok = await withCheckedContinuation { cont in
                    source.device.download(objectID: item.entry.id, to: local.path,
                                           progress: { _, _ in true },
                                           completion: { cont.resume(returning: $0) })
                }
                guard ok else {
                    try? FileManager.default.removeItem(at: local)
                    source.appendLog(L10n.current.fetchFailed(item.entry.name))
                    continue
                }
                guard source.generation == sourceGen, target.generation == targetGen else {
                    try? FileManager.default.removeItem(at: local)
                    source.appendLog(L10n.current.sessionChanged)
                    break
                }
                let (sent, errMsg) = await withCheckedContinuation { cont in
                    target.device.upload(localPath: local.path, fileName: finalName,
                                         parentID: destParent, storageID: targetStorage) {
                        cont.resume(returning: ($0, $1))
                    }
                }
                if sent { sentIDs.insert(item.entry.id) }
                source.appendLog(sent
                    ? L10n.current.sentTo(target.info?.name ?? "Device", target.currentPath, finalName)
                    : L10n.current.sendFailed(item.entry.name, target.currentPath, errMsg))
                try? FileManager.default.removeItem(at: local)
            }
            for id in sentIDs { source.selection.removeValue(forKey: id) }
            target.loadCurrentFolder()
        }
    }
}
