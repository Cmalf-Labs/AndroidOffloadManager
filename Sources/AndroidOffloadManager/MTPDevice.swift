import Foundation
import CLibMTP

/// Satu sesi MTP. MTP hanya boleh satu operasi dalam satu waktu,
/// jadi semua panggilan libmtp lewat serial queue ini.
final class MTPDevice {
    private let queue = DispatchQueue(label: "id.cmalf.mtp.serial")
    private var device: UnsafeMutablePointer<LIBMTP_mtpdevice_t>?
    /// Identitas USB device yang sedang dibuka ("bus:device"), untuk
    /// mencegah dua sesi membuka HP yang sama.
    private var _rawIdentity: String?
    private var _storedStorageID: UInt32?
    private let stateLock = NSLock()
    private static let initOnce: Void = { LIBMTP_Init() }()

    var rawIdentity: String? {
        stateLock.lock(); defer { stateLock.unlock() }
        return _rawIdentity
    }

    deinit {
        if let device { LIBMTP_Release_Device(device) }
    }

    /// Sanitasi satu komponen nama path dari perangkat: cegah traversal.
    static func safeComponent(_ name: String) -> String {
        var s = name.replacingOccurrences(of: "/", with: "_")
                    .replacingOccurrences(of: "\0", with: "_")
        if s.isEmpty || s == "." || s == ".." { s = "_" }
        return s
    }

    struct Info {
        var name: String
        var manufacturer: String
        var model: String
        var storageDescription: String
        var maxCapacity: UInt64
        var freeSpace: UInt64
    }

    enum MTPError: LocalizedError {
        case noDevice
        case openFailed
        case allDevicesInUse(Int)
        var errorDescription: String? {
            switch self {
            case .noDevice:
                return L10n.current.noDevice
            case .openFailed:
                return L10n.current.openFailed
            case .allDevicesInUse(let n):
                return L10n.current.allDevicesInUse(n)
            }
        }
    }

    /// Deteksi + buka device pertama, kembalikan info storage-nya.
    func connect(excluding: Set<String> = [], completion: @escaping (Result<Info, Error>) -> Void) {
        queue.async { [self] in
            _ = Self.initOnce
            disconnectLocked()

            var rawDevices: UnsafeMutablePointer<LIBMTP_raw_device_t>?
            var count: Int32 = 0
            let detect = LIBMTP_Detect_Raw_Devices(&rawDevices, &count)
            guard detect == LIBMTP_ERROR_NONE, count > 0, let rawDevices else {
                DispatchQueue.main.async { completion(.failure(MTPError.noDevice)) }
                return
            }
            defer { free(rawDevices) }

            var chosen: Int?
            for i in 0..<Int(count) {
                let identity = "\(rawDevices[i].bus_location):\(rawDevices[i].devnum)"
                if !excluding.contains(identity) { chosen = i; break }
            }
            guard let chosen else {
                // Semua device terdeteksi sudah dibuka tab lain — ini
                // bukan kegagalan membuka, memang tidak ada HP kedua.
                DispatchQueue.main.async {
                    completion(.failure(MTPError.allDevicesInUse(Int(count))))
                }
                return
            }
            guard let opened = LIBMTP_Open_Raw_Device_Uncached(&rawDevices[chosen]) else {
                DispatchQueue.main.async { completion(.failure(MTPError.openFailed)) }
                return
            }
            device = opened
            stateLock.lock()
            _rawIdentity = "\(rawDevices[chosen].bus_location):\(rawDevices[chosen].devnum)"
            stateLock.unlock()

            func cstr(_ p: UnsafeMutablePointer<CChar>?) -> String {
                guard let p else { return "—" }
                defer { free(p) }
                return String(cString: p)
            }

            _ = LIBMTP_Get_Storage(opened, LIBMTP_STORAGE_SORTBY_NOTSORTED)
            let storage = opened.pointee.storage
            stateLock.lock(); _storedStorageID = storage?.pointee.id; stateLock.unlock()
            let friendly = cstr(LIBMTP_Get_Friendlyname(opened))
            let model = cstr(LIBMTP_Get_Modelname(opened))
            let info = Info(
                name: friendly.isEmpty || friendly == "—" ? model : friendly,
                manufacturer: cstr(LIBMTP_Get_Manufacturername(opened)),
                model: model,
                storageDescription: storage.flatMap { $0.pointee.StorageDescription.map { String(cString: $0) } } ?? "—",
                maxCapacity: storage?.pointee.MaxCapacity ?? 0,
                freeSpace: storage?.pointee.FreeSpaceInBytes ?? 0
            )
            DispatchQueue.main.async { completion(.success(info)) }
        }
    }

    func disconnect() {
        queue.async { [self] in disconnectLocked() }
    }

    private func disconnectLocked() {
        if let device {
            LIBMTP_Release_Device(device)
            self.device = nil
            stateLock.lock(); _storedStorageID = nil; _rawIdentity = nil; stateLock.unlock()
        }
    }
}

extension MTPDevice {
    struct Entry: Identifiable {
        var id: UInt32          // object id, hanya berlaku per sesi
        var parentID: UInt32
        var storageID: UInt32
        var name: String
        var size: UInt64
        var isFolder: Bool
        var modified: Date
    }

    /// Daftar isi satu folder (mode uncached, per folder).
    /// parentID 0xFFFFFFFF = root storage.
    func listFolder(storageID: UInt32, parentID: UInt32,
                    completion: @escaping (Result<[Entry], Error>) -> Void) {
        queue.async { [self] in
            guard let device else {
                DispatchQueue.main.async { completion(.failure(MTPError.noDevice)) }
                return
            }
            var entries: [Entry] = []
            var node = LIBMTP_Get_Files_And_Folders(device, storageID, parentID)
            if node == nil, let err = LIBMTP_Get_Errorstack(device) {
                let message = err.pointee.error_text.map { String(cString: $0) } ?? "MTP error"
                LIBMTP_Clear_Errorstack(device)
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "MTP", code: 1,
                        userInfo: [NSLocalizedDescriptionKey: message])))
                }
                return
            }
            while let current = node {
                let f = current.pointee
                entries.append(Entry(
                    id: f.item_id,
                    parentID: f.parent_id,
                    storageID: f.storage_id,
                    name: f.filename.map { String(cString: $0) } ?? "—",
                    size: f.filesize,
                    isFolder: f.filetype == LIBMTP_FILETYPE_FOLDER,
                    modified: Date(timeIntervalSince1970: TimeInterval(f.modificationdate))
                ))
                node = f.next
                LIBMTP_destroy_file_t(current)
            }
            entries.sort {
                if $0.isFolder != $1.isFolder { return $0.isFolder }
                return $0.size > $1.size
            }
            DispatchQueue.main.async { completion(.success(entries)) }
        }
    }

    var firstStorageID: UInt32? {
        stateLock.lock(); defer { stateLock.unlock() }
        return _storedStorageID
    }
}

extension MTPDevice {
    /// Ambil pesan error teratas dari error stack libmtp lalu bersihkan.
    /// Harus dipanggil di serial queue, sebelum operasi libmtp berikutnya.
    private func popErrorText() -> String? {
        guard let device, let err = LIBMTP_Get_Errorstack(device) else { return nil }
        let message = err.pointee.error_text.map { String(cString: $0) }
        LIBMTP_Clear_Errorstack(device)
        return message
    }

    /// Baca ulang info storage (ruang bebas/kapasitas) dari perangkat.
    func refreshStorage(completion: @escaping ((free: UInt64, max: UInt64)?) -> Void) {
        queue.async { [self] in
            guard let device else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            _ = LIBMTP_Get_Storage(device, LIBMTP_STORAGE_SORTBY_NOTSORTED)
            let storage = device.pointee.storage
            let result = storage.map { (free: $0.pointee.FreeSpaceInBytes, max: $0.pointee.MaxCapacity) }
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Download satu file ke path lokal (tulis ke .partial dulu oleh caller).
    /// Progress callback dari queue MTP; completion (sukses, alasan gagal).
    func download(objectID: UInt32, to localPath: String,
                  progress: @escaping (UInt64, UInt64) -> Bool,
                  completion: @escaping (Bool, String?) -> Void) {
        queue.async { [self] in
            guard let device else {
                DispatchQueue.main.async { completion(false, L10n.current.deviceNotConnected) }
                return
            }
            final class Box { var cb: (UInt64, UInt64) -> Bool; init(_ cb: @escaping (UInt64, UInt64) -> Bool) { self.cb = cb } }
            let box = Box(progress)
            let ctx = Unmanaged.passRetained(box).toOpaque()
            let result = LIBMTP_Get_File_To_File(device, objectID, localPath, { sent, total, data in
                guard let data else { return 0 }
                let box = Unmanaged<Box>.fromOpaque(data).takeUnretainedValue()
                // Non-nol = batalkan transfer libmtp (H4).
                return box.cb(sent, total) ? 0 : 1
            }, ctx)
            Unmanaged<Box>.fromOpaque(ctx).release()
            let errorText = result != 0 ? popErrorText() : nil
            DispatchQueue.main.async { completion(result == 0, errorText) }
        }
    }

    func deleteObject(objectID: UInt32, completion: @escaping (Bool, String?) -> Void) {
        queue.async { [self] in
            guard let device else {
                DispatchQueue.main.async { completion(false, L10n.current.deviceNotConnected) }
                return
            }
            let result = LIBMTP_Delete_Object(device, objectID)
            let errorText = result != 0 ? popErrorText() : nil
            DispatchQueue.main.async { completion(result == 0, errorText) }
        }
    }
}


extension MTPDevice {
    struct CollectedFile {
        var entry: Entry
        var relativePath: String   // path relatif dari folder tujuan
        var fromFolder: Bool = false
    }

    /// Kumpulkan semua file di bawah folder secara rekursif (serial queue).
    /// folderPaths memuat path relatif semua folder (termasuk yang kosong),
    /// supaya struktur bisa dibuat ulang utuh di tujuan.
    func collectFiles(storageID: UInt32, folder: Entry, prefix: String,
                      completion: @escaping ([CollectedFile], [Entry], [String], Bool) -> Void) {
        queue.async { [self] in
            var result: [CollectedFile] = []
            var folders: [Entry] = []
            var folderPaths: [String] = [prefix]
            var scanOK = true
            var visitedFolders: Set<UInt32> = [folder.id]
            func walk(parentID: UInt32, prefix: String, depth: Int) {
                guard depth <= 32 else { scanOK = false; return }
                guard let device else { scanOK = false; return }
                var node = LIBMTP_Get_Files_And_Folders(device, storageID, parentID)
                if node == nil, let err = LIBMTP_Get_Errorstack(device) {
                    _ = err
                    scanOK = false
                    LIBMTP_Clear_Errorstack(device)
                }
                while let current = node {
                    let f = current.pointee
                    let name = f.filename.map { String(cString: $0) } ?? "—"
                    let entry = Entry(id: f.item_id, parentID: f.parent_id,
                                      storageID: f.storage_id, name: name,
                                      size: f.filesize,
                                      isFolder: f.filetype == LIBMTP_FILETYPE_FOLDER,
                                      modified: Date(timeIntervalSince1970: TimeInterval(f.modificationdate)))
                    node = f.next
                    LIBMTP_destroy_file_t(current)
                    let safe = Self.safeComponent(name)
                    if entry.isFolder {
                        guard visitedFolders.insert(entry.id).inserted else {
                            scanOK = false
                            continue
                        }
                        folderPaths.append(prefix + "/" + safe)
                        walk(parentID: entry.id, prefix: prefix + "/" + safe, depth: depth + 1)
                        folders.append(entry)   // anak dulu, induk belakangan
                    } else {
                        result.append(CollectedFile(entry: entry, relativePath: prefix + "/" + safe, fromFolder: true))
                    }
                }
            }
            walk(parentID: folder.id, prefix: prefix, depth: 0)
            folders.append(folder)
            DispatchQueue.main.async { completion(result, folders, folderPaths, scanOK) }
        }
    }
}


extension MTPDevice {
    /// Jumlah device MTP terdeteksi saat ini.
    private static let detectQueue = DispatchQueue(label: "id.cmalf.mtp.detect")
    static func detectedCount(completion: @escaping (Int) -> Void) {
        detectQueue.async {
            _ = initOnce
            var raw: UnsafeMutablePointer<LIBMTP_raw_device_t>?
            var count: Int32 = 0
            let r = LIBMTP_Detect_Raw_Devices(&raw, &count)
            if let raw { free(raw) }
            DispatchQueue.main.async { completion(r == LIBMTP_ERROR_NONE ? Int(count) : 0) }
        }
    }

    /// Upload file lokal ke folder tujuan di HP ini.
    func upload(localPath: String, fileName: String, parentID: UInt32, storageID: UInt32,
                completion: @escaping (Bool, String) -> Void) {
        queue.async { [self] in
            guard let device else {
                DispatchQueue.main.async { completion(false, L10n.current.deviceNotConnected) }
                return
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: localPath))
                .flatMap { ($0[.size] as? NSNumber)?.uint64Value } ?? 0
            var file = LIBMTP_file_t()
            guard let dupName = strdup(fileName) else {
                DispatchQueue.main.async { completion(false, "Out of memory") }
                return
            }
            file.filename = dupName
            file.filesize = size
            file.filetype = LIBMTP_FILETYPE_UNKNOWN
            file.parent_id = parentID
            file.storage_id = storageID
            let result = LIBMTP_Send_File_From_File(device, localPath, &file, nil, nil)
            free(file.filename)
            var message = ""
            if result != 0 {
                if let err = LIBMTP_Get_Errorstack(device) {
                    message = err.pointee.error_text.map { String(cString: $0) } ?? "MTP error"
                }
                LIBMTP_Clear_Errorstack(device)
            }
            DispatchQueue.main.async { completion(result == 0, message) }
        }
    }
}


extension MTPDevice {
    /// Buat folder di HP ini; kembalikan object ID barunya (0 = gagal).
    func createFolder(name: String, parentID: UInt32, storageID: UInt32,
                      completion: @escaping (UInt32) -> Void) {
        queue.async { [self] in
            guard let device else {
                DispatchQueue.main.async { completion(0) }
                return
            }
            guard let cname = strdup(name) else {
                DispatchQueue.main.async { completion(0) }
                return
            }
            let id = LIBMTP_Create_Folder(device, cname, parentID, storageID)
            free(cname)
            if id == 0 { LIBMTP_Clear_Errorstack(device) }
            DispatchQueue.main.async { completion(id) }
        }
    }
}
