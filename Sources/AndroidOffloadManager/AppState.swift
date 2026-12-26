import Combine
import Foundation
import SwiftUI

@MainActor
final class Session: ObservableObject, Identifiable {
    let id = UUID()
    let slot: Int
    let device = MTPDevice()
    private var cancellables: Set<AnyCancellable> = []
    init(slot: Int) {
        self.slot = slot
        transfer.device = device
        // Perubahan TransferManager (progress, selesai) harus menggambar
        // ulang SessionView; tanpa ini UI bisa tertahan di state lama
        // (tombol Cancel + tanpa tombol tutup) sampai ada klik lain.
        transfer.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }
    @Published var info: MTPDevice.Info?
    @Published var statusText = L10n.current.notConnected
    @Published var isBusy = false
    @Published var log: [String] = []
    /// Total baris log sejak aplikasi dibuka (UI menyimpan 20.000 terakhir).
    @Published var logTotal = 0
    /// Generasi sesi: naik setiap connect/disconnect. Object ID hanya
    /// berlaku untuk generasi saat ia dikumpulkan (H1).
    private(set) var generation = 0

    /// Log UI dibatasi 20.000 baris terakhir — cukup untuk transfer
    /// belasan ribu file tanpa bukti transfer hilang di tengah jalan.
    func appendLog(_ line: String) {
        logTotal += 1
        log.append(line)
        if log.count > 20_000 { log.removeFirst(log.count - 20_000) }
    }
    var logText: String { log.joined(separator: "\n") }
    func clearLog() { log = []; logTotal = 0 }
    /// Seleksi persisten lintas folder: objectID -> (entry, prefix path relatif)
    @Published var selection: [UInt32: (entry: MTPDevice.Entry, prefix: String)] = [:]
    var selectedIDs: Set<UInt32> { Set(selection.keys) }
    @Published var destination: URL?
    @Published var deleteAfterCopy = false
    /// Lewati folder cache .thumbnails saat scan (default menyala).
    @Published var skipCacheFolders = true
    /// Perkiraan ruang bebas selama transfer: angka connect + byte yang
    /// sudah terhapus. Di akhir transfer diganti angka resmi perangkat.
    @Published var freedEstimate: UInt64 = 0
    var displayFreeSpace: UInt64 {
        guard let info else { return 0 }
        return min(info.freeSpace + freedEstimate, info.maxCapacity)
    }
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

    /// Centang folder akar dari sidebar (path selalu dari root).
    func toggleRootSelection(_ entry: MTPDevice.Entry, on: Bool) {
        if on {
            selection[entry.id] = (entry, MTPDevice.safeComponent(entry.name))
        } else {
            selection.removeValue(forKey: entry.id)
        }
    }
    /// Nama folder leluhur yang tercentang, jika isi folder saat ini
    /// ikut terpilih lewat centang folder induknya.
    var inheritedFromName: String? {
        pathStack.first { selection[$0.id] != nil }?.name
    }

    /// Scan seleksi jadi daftar file final. Dipanggil sebelum konfirmasi
    /// supaya jumlah file & total ukuran yang tampil adalah angka asli.
    /// True selama scan seleksi berjalan (sebelum popup konfirmasi).
    @Published var isScanning = false
    func scanSelection() async -> (files: [MTPDevice.CollectedFile], folders: [MTPDevice.Entry], scanOK: Bool) {
        isScanning = true
        defer { isScanning = false }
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
                // Folder yang dicentang user sendiri TIDAK ikut dihapus:
                // hanya isinya yang ditransfer+dihapus, folder akarnya
                // tetap ada di Android. Subfolder kosong di dalamnya
                // tetap dibersihkan.
                folders.append(contentsOf: subfolders.filter { $0.id != entry.id })
                appendLog(L10n.current.folderQueued(entry.name, files.count))
            } else {
                collected.append(.init(entry: entry, relativePath: prefix))
            }
        }
        var seenIDs = Set<UInt32>()
        collected = collected.filter { seenIDs.insert($0.entry.id).inserted }
        if skipCacheFolders {
            let before = collected.count
            collected = collected.filter { item in
                !item.relativePath.split(separator: "/")
                    .contains { $0.lowercased() == ".thumbnails" }
            }
            let skipped = before - collected.count
            if skipped > 0 { appendLog(L10n.current.cacheSkipped(skipped)) }
            folders.removeAll { $0.name.lowercased() == ".thumbnails" }
        }
        var seenFolders = Set<UInt32>()
        folders = folders.filter { seenFolders.insert($0.id).inserted }
        return (collected, folders, scanOK)
    }

    private var lastRunDestination: URL?
    private var lastRunDelete = false
    func startTransfer(collected: [MTPDevice.CollectedFile], folders: [MTPDevice.Entry],
                       destinationOverride: URL? = nil, deleteOverride: Bool? = nil) {
        guard let destination = destinationOverride ?? destination, !collected.isEmpty else { return }
        let deleteAfter = deleteOverride ?? deleteAfterCopy
        lastRunDestination = destination
        lastRunDelete = deleteAfter
        let mode: TransferManager.Mode = deleteAfter ? .copyAndDelete : .copyOnly
        let gen = generation
        // Folder yang sedang dibuka bisa ikut terhapus (mis. Pictures
        // dicentang dari sidebar saat berada di dalamnya); reload-nya
        // akan gagal PTP 02f6 karena object ID-nya sudah tidak ada.
        let currentFolderMayBeDeleted = deleteAfter
            && pathStack.contains { selection[$0.id] != nil }
        freedEstimate = 0
        Task {
            let succeeded = await transfer.run(
                collected: collected, folders: folders, destination: destination, mode: mode,
                isSessionValid: { [weak self] in self?.generation == gen },
                onDeleted: { [weak self] bytes in self?.freedEstimate += bytes }
            ) { [weak self] line in
                self?.appendLog(line)
            }
            // M9: hanya item sukses yang dibersihkan dari seleksi.
            for id in succeeded { self.selection.removeValue(forKey: id) }
            // Angka resmi ruang bebas dari perangkat menggantikan perkiraan.
            self.refreshStorageInfo()
            if deleteAfter {
                if currentFolderMayBeDeleted {
                    self.pathStack = []
                    self.loadFolder(parentID: 0xFFFF_FFFF)
                } else {
                    self.loadFolder(parentID: self.pathStack.last?.id ?? 0xFFFF_FFFF)
                }
            }
        }
    }

    /// Ulangi hanya item yang gagal pada run terakhir.
    func retryFailed() {
        let failed = transfer.failedCollected
        guard !failed.isEmpty, !transfer.isRunning else { return }
        // Retry memakai tujuan + mode run aslinya, bukan toggle saat ini.
        startTransfer(collected: failed, folders: [],
                      destinationOverride: lastRunDestination,
                      deleteOverride: lastRunDelete)
    }

    func refreshStorageInfo() {
        let gen = generation
        device.refreshStorage { [weak self] result in
            guard let self, self.generation == gen, let result,
                  var info = self.info else { return }
            info.freeSpace = result.free
            info.maxCapacity = result.max
            self.info = info
            self.freedEstimate = 0
        }
    }

    // Browser
    @Published var entries: [MTPDevice.Entry] = []
    /// Isi root storage, untuk sidebar folder akar.
    @Published var rootEntries: [MTPDevice.Entry] = []
    @Published var pathStack: [(id: UInt32, name: String)] = []
    enum SortKey { case name, size, modified }
    @Published var sortKey: SortKey = .size
    @Published var sortAscending = false
    var sortedEntries: [MTPDevice.Entry] {
        entries.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            let result: Bool
            switch sortKey {
            case .name: result = a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            case .size: result = a.size < b.size
            case .modified: result = a.modified < b.modified
            }
            return sortAscending ? result : !result
        }
    }
    func toggleSort(_ key: SortKey) {
        if sortKey == key { sortAscending.toggle() }
        else { sortKey = key; sortAscending = key == .name }
    }
    /// Lompat ke folder akar dari sidebar.
    func openRootFolder(_ entry: MTPDevice.Entry) {
        guard entry.isFolder else { return }
        pathStack = [(entry.id, entry.name)]
        loadFolder(parentID: entry.id)
    }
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
                self.freedEstimate = 0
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
        rootEntries = []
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
                if parentID == 0xFFFF_FFFF { self.rootEntries = entries }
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
    private var cancellables: Set<AnyCancellable> = []

    init() {
        // Label tab Device 1/2 harus langsung berubah jadi nama HP saat
        // connect selesai, tanpa menunggu Refresh: teruskan perubahan
        // info sesi ke RootState supaya Picker ikut digambar ulang.
        for session in sessions {
            session.$info
                .sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &cancellables)
        }
    }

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
                let (ok, fetchError) = await withCheckedContinuation { cont in
                    source.device.download(objectID: item.entry.id, to: local.path,
                                           progress: { _, _ in true },
                                           completion: { cont.resume(returning: ($0, $1)) })
                }
                guard ok else {
                    try? FileManager.default.removeItem(at: local)
                    source.appendLog(L10n.current.fetchFailed(item.entry.name)
                        + (fetchError.map { ": \($0)" } ?? ""))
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
