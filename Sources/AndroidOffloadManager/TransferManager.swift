import Foundation

/// Queue transfer sekuensial: copy → verifikasi ukuran → (opsional) hapus sumber.
/// File ditulis ke .partial dulu, rename setelah ukuran cocok.
/// File yang sudah ada di tujuan dengan ukuran sama di-skip (resume).
@MainActor
final class TransferManager: ObservableObject {
    var device: MTPDevice!
    enum Mode { case copyOnly, copyAndDelete }
    struct Job: Identifiable {
        var id: UInt32
        var name: String
        var size: UInt64
        var state: String = L10n.current.jobWaiting
    }

    @Published var jobs: [Job] = []
    @Published var isRunning = false
    @Published var currentProgress: Double = 0
    private let cancelLock = NSLock()
    private var _cancelled = false
    private var cancelled: Bool {
        get { cancelLock.lock(); defer { cancelLock.unlock() }; return _cancelled }
        set { cancelLock.lock(); _cancelled = newValue; cancelLock.unlock() }
    }

    func cancel() { cancelled = true }

    /// M4: tolak bila komponen tujuan yang sudah ada adalah symlink.
    static func destinationHasSymlink(base: URL, relativePath: String) -> Bool {
        var current = base
        for part in relativePath.split(separator: "/") {
            current = current.appendingPathComponent(String(part))
            if (try? current.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
                return true
            }
        }
        return false
    }

    /// Nama bebas berikutnya "nama (1).ext", "nama (2).ext", dst.
    /// `taken` berisi nama yang sudah dipakai, huruf kecil semua
    /// (perbandingan case-insensitive).
    static func uniqueFileName(_ name: String, taken: Set<String>) -> String {
        if !taken.contains(name.lowercased()) { return name }
        let ns = name as NSString
        var ext = ns.pathExtension
        var stem = ext.isEmpty ? name : ns.deletingPathExtension
        // File tersembunyi seperti ".bh": jangan sampai stem kosong.
        if stem.isEmpty || stem == "." { stem = name; ext = "" }
        var n = 1
        while true {
            let candidate = ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)"
            if !taken.contains(candidate.lowercased()) { return candidate }
            n += 1
        }
    }

    /// Mengembalikan object ID yang sukses (termasuk skip-resume) agar
    /// seleksi hanya dibersihkan untuk item itu (M9).
    @discardableResult
    func run(collected: [MTPDevice.CollectedFile], folders: [MTPDevice.Entry], destination: URL, mode: Mode,
             isSessionValid: @escaping () -> Bool = { true },
             log: @escaping (String) -> Void) async -> Set<UInt32> {
        var succeeded: Set<UInt32> = []
        // Path tujuan (huruf kecil) yang sudah diklaim run ini, termasuk
        // hasil rename dan resume-skip. Item berikutnya yang bertabrakan
        // dengan klaim ini di-rename, bukan di-skip/ditimpa (H2).
        var claimed: Set<String> = []
        let files = collected.map(\.entry)
        jobs = collected.map { Job(id: $0.entry.id, name: $0.relativePath, size: $0.entry.size) }
        isRunning = true
        cancelled = false
        defer { isRunning = false }

        for (index, item) in collected.enumerated() {
            let entry = item.entry
            if cancelled { log(L10n.current.transferCancelled); break }
            guard isSessionValid() else { log(L10n.current.sessionChanged); break }
            let originalDest = destination.appendingPathComponent(item.relativePath)
            // M4: symlink di pohon tujuan — lewati.
            if Self.destinationHasSymlink(base: destination, relativePath: item.relativePath) {
                jobs[index].state = L10n.current.jobConflict
                log(L10n.current.symlinkLog(item.relativePath))
                continue
            }
            try? FileManager.default.createDirectory(
                at: originalDest.deletingLastPathComponent(), withIntermediateDirectories: true)

            let alreadyClaimed = claimed.contains(item.relativePath.lowercased())
            // Resume-skip: file reguler sudah ada & ukuran sama, dan path
            // belum diklaim item lain run ini. Ukuran 0 tidak pernah
            // dianggap terverifikasi. Sumber TIDAK dihapus (isi belum
            // terverifikasi) — perilaku lama dipertahankan.
            if !alreadyClaimed, entry.size > 0,
               let attrs = try? FileManager.default.attributesOfItem(atPath: originalDest.path),
               attrs[.type] as? FileAttributeType == .typeRegular,
               (attrs[.size] as? NSNumber)?.uint64Value == entry.size {
                claimed.insert(item.relativePath.lowercased())
                jobs[index].state = L10n.current.jobSkip
                log(L10n.current.skipLog(entry.name))
                succeeded.insert(entry.id)
                continue
            }
            // H2/H3: nama tujuan sudah dipakai (file lama beda ukuran, atau
            // tabrakan dengan item lain run ini) — simpan dengan nama baru
            // "nama (1).ext" dst, tidak pernah menimpa. Kandidat juga harus
            // bebas dari file .partial-nya.
            var dest = originalDest
            var finalRelativePath = item.relativePath
            if alreadyClaimed || FileManager.default.fileExists(atPath: originalDest.path) {
                let dir = originalDest.deletingLastPathComponent()
                let relDir = (item.relativePath as NSString).deletingLastPathComponent
                var taken = Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path))?.map { $0.lowercased() } ?? [])
                for path in claimed where (path as NSString).deletingLastPathComponent == relDir.lowercased() {
                    taken.insert((path as NSString).lastPathComponent)
                }
                var candidate = Self.uniqueFileName(originalDest.lastPathComponent, taken: taken)
                while taken.contains((candidate + ".partial").lowercased()) {
                    taken.insert(candidate.lowercased())
                    candidate = Self.uniqueFileName(originalDest.lastPathComponent, taken: taken)
                }
                dest = dir.appendingPathComponent(candidate)
                finalRelativePath = relDir.isEmpty || relDir == "." ? candidate : relDir + "/" + candidate
                jobs[index].name = finalRelativePath
                log(L10n.current.renamedLog(item.relativePath, finalRelativePath))
            }
            claimed.insert(finalRelativePath.lowercased())
            let partial = dest.appendingPathExtension("partial")

            var success = false
            for attempt in 1...3 {
                if cancelled { break }
                jobs[index].state = attempt == 1 ? L10n.current.jobCopying : L10n.current.jobRetry(attempt)
                try? FileManager.default.removeItem(at: partial)
                success = await download(entry, to: partial)
                if success && entry.size == 0
                    && !FileManager.default.fileExists(atPath: partial.path) {
                    FileManager.default.createFile(atPath: partial.path, contents: nil)
                }
                if success {
                    let size = (try? FileManager.default.attributesOfItem(atPath: partial.path))
                        .flatMap { ($0[.size] as? NSNumber)?.uint64Value } ?? 0
                    if size == entry.size {
                        do {
                            // dest bebas saat dipilih; moveItem gagal bila
                            // sesuatu muncul di sana di tengah jalan —
                            // tidak ada jalur yang menimpa file lama.
                            try FileManager.default.moveItem(at: partial, to: dest)
                            jobs[index].state = L10n.current.jobDone
                            log(L10n.current.doneLog(entry.name, entry.size))
                        } catch {
                            success = false
                            jobs[index].state = L10n.current.jobRenameFailed
                            log(L10n.current.renameFailedLog(entry.name, error.localizedDescription))
                            try? FileManager.default.removeItem(at: partial)
                        }
                    } else {
                        success = false
                        jobs[index].state = L10n.current.jobSizeMismatch
                        log(L10n.current.sizeMismatchLog(entry.name, size, entry.size))
                        try? FileManager.default.removeItem(at: partial)
                    }
                }
                if success { break }
            }
            if !success {
                try? FileManager.default.removeItem(at: partial)
                if cancelled {
                    jobs[index].state = L10n.current.jobCancelled
                } else {
                    jobs[index].state = L10n.current.jobFailed
                    log(L10n.current.failedAfterRetries(entry.name))
                }
            }
            if success {
                succeeded.insert(entry.id)
                // H4/H1: cancel atau sesi berubah setelah download —
                // salinan boleh tinggal, sumber TIDAK dihapus.
                if mode == .copyAndDelete && !cancelled && isSessionValid() {
                    await delete(entry, index: index, log: log)
                }
            }
            currentProgress = Double(index + 1) / Double(max(files.count, 1))
        }

        // Hapus folder yang sudah kosong — hanya mode delete, tidak dibatalkan,
        // dan semua job berakhir terhapus. Folder gagal hapus (masih ada isi
        // yang tidak ikut terpilih) dibiarkan dan dicatat.
        if mode == .copyAndDelete && !cancelled && isSessionValid()
            && jobs.allSatisfy({ $0.state == L10n.current.jobDoneDeleted }) {
            for folder in folders {
                let ok = await withCheckedContinuation { cont in
                    device.deleteObject(objectID: folder.id) { cont.resume(returning: $0) }
                }
                log(ok ? L10n.current.emptyFolderDeleted(folder.name) : L10n.current.folderKept(folder.name))
            }
        }
        return succeeded
    }

    private func download(_ entry: MTPDevice.Entry, to partial: URL) async -> Bool {
        await withCheckedContinuation { cont in
            device.download(objectID: entry.id, to: partial.path,
                                      progress: { [weak self] sent, total in
                                          if total > 0 {
                                              Task { @MainActor in
                                                  self?.currentProgress = Double(sent) / Double(total)
                                              }
                                          }
                                          return !(self?.cancelled ?? true)
                                      },
                                      completion: { cont.resume(returning: $0) })
        }
    }

    private func delete(_ entry: MTPDevice.Entry, index: Int,
                        log: @escaping (String) -> Void) async {
        let ok = await withCheckedContinuation { cont in
            device.deleteObject(objectID: entry.id) { cont.resume(returning: $0) }
        }
        jobs[index].state = ok ? L10n.current.jobDoneDeleted : L10n.current.jobDoneDeleteFailed
        log(ok ? L10n.current.deletedFromAndroid(entry.name) : L10n.current.deleteFromAndroidFailed(entry.name))
    }
}
