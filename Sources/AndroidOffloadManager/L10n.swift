import Foundation

/// Lokalisasi sederhana ID/EN. Default Indonesia, pilihan disimpan.
enum Lang: String, CaseIterable {
    case id, en
    var label: String { self == .id ? "Bahasa Indonesia" : "English" }
}

struct L10n {
    var lang: Lang
    private func t(_ id: String, _ en: String) -> String { lang == .id ? id : en }

    var pickModeTitle: String { t("Mau transfer ke mana?", "Where do you want to transfer?") }
    var modeBackup: String { t("Android ke Mac", "Android to Mac") }
    var modeBackupSub: String { t("Backup & kosongkan HP penuh\nCopy terverifikasi, hapus aman",
                                   "Back up & empty a full phone\nVerified copy, safe delete") }
    var modePhone: String { t("Antar Device", "Device to Device") }
    var modePhoneSub: String { t("Pindah file dari satu perangkat Android\nke perangkat lain lewat Mac",
                                  "Move files from one Android device\nto another via your Mac") }
    var connect: String { t("Hubungkan", "Connect") }
    var disconnect: String { t("Putuskan", "Disconnect") }
    var notConnected: String { t("Belum terhubung", "Not connected") }
    var freeOf: String { t("Bebas", "Free") }
    var of: String { t("dari", "of") }
    var emptyHint: String { t("Hubungkan perangkat Android Anda untuk mulai.",
                               "Connect your Android device to get started.") }
    func steps(phoneToPhone: Bool) -> [String] {
        if phoneToPhone {
            return lang == .id
            ? ["Hubungkan kedua perangkat dengan kabel data, unlock, pilih \"File Transfer\" (MTP) di keduanya.",
               "Klik Hubungkan di tab Device 1 dan Device 2.",
               "Di tab penerima, buka folder tujuan (root tidak bisa ditulis lewat MTP).",
               "Di tab pengirim, centang file/folder lalu klik Kirim ke Device Lain. Struktur folder dibuat ulang di penerima."]
            : ["Connect both devices with data cables, unlock them, choose \"File Transfer\" (MTP) on both.",
               "Click Connect on the Device 1 and Device 2 tabs.",
               "On the receiving tab, open the destination folder (the storage root is not writable over MTP).",
               "On the sending tab, check files/folders and click Send to Other Device. Folder structure is recreated on the receiver."]
        }
        return lang == .id
        ? ["Gunakan kabel USB yang mendukung transfer data (bukan kabel charge-only).",
           "Buka kunci layar perangkat dan setujui prompt koneksi bila muncul.",
           "Pada notifikasi USB, pilih \"File Transfer\" (MTP).",
           "Klik Hubungkan. Perangkat akan muncul sebagai Device 1 / Device 2."]
        : ["Use a USB cable that supports data transfer (not charge-only).",
           "Unlock your device and approve the connection prompt if shown.",
           "In the USB notification, choose \"File Transfer\" (MTP).",
           "Click Connect. Your device appears as Device 1 / Device 2."]
    }
    var safetyNote: String {
        t("File tidak pernah dihapus sebelum salinannya terverifikasi di Mac.",
          "Files are never deleted before their copy is verified on your Mac.")
    }
    var items: String { t("item", "items") }
    var clearSelection: String { t("Bersihkan pilihan", "Clear selection") }
    var pickDestination: String { t("Pilih Folder Tujuan…", "Choose Destination…") }
    var noDestination: String { t("Belum dipilih", "Not chosen") }
    var deleteAfter: String { t("Hapus dari Android setelah terverifikasi",
                                 "Delete from Android after verification") }
    var selectHint: String { t("Centang file/folder untuk disalin (bisa beda folder)",
                                "Check files/folders to copy (across folders OK)") }
    func selectedCount(_ n: Int) -> String {
        t("\(n) item dipilih dari semua folder", "\(n) items selected across folders")
    }
    var copy: String { "Copy" }
    var copyDelete: String { "Copy & Delete" }
    var sendOther: String { t("Kirim ke Device Lain", "Send to Other Device") }
    var cancel: String { t("Batal", "Cancel") }
    var queue: String { t("Antrean transfer", "Transfer queue") }
    var log: String { "Log" }
    func detected(_ n: Int) -> String { t("\(n) perangkat terdeteksi", "\(n) devices detected") }
    var refresh: String { "Refresh" }
    func targetFolder(_ phone: String, _ path: String) -> String {
        t("Tujuan: folder yang sedang dibuka di tab \(phone) — \(path)",
          "Destination: the folder open in the \(phone) tab — \(path)")
    }
    var otherPhone: String { t("device lain", "other device") }
}

extension L10n {
    static var current: L10n {
        L10n(lang: Lang(rawValue: UserDefaults.standard.string(forKey: "lang") ?? "id") ?? .id)
    }
    func connected(_ who: String, _ storage: String) -> String {
        t("Terhubung ke \(who) — \(storage)", "Connected to \(who) — \(storage)")
    }
    func failed(_ msg: String) -> String { t("Gagal: \(msg)", "Failed: \(msg)") }
    func folderQueued(_ name: String, _ n: Int) -> String {
        t("Folder \(name): \(n) file diantrekan.", "Folder \(name): \(n) files queued.")
    }
    var targetNotConnected: String { t("Device tujuan belum terhubung.", "Receiving device is not connected.") }
    var openTargetFolderFirst: String {
        t("Buka folder tujuan di tab penerima dulu — root storage Android tidak bisa ditulis lewat MTP.",
          "Open a destination folder on the receiving tab first — the Android storage root is not writable over MTP.")
    }
    func fetchFailed(_ name: String) -> String {
        t("Gagal mengambil \(name) dari HP sumber.", "Failed to fetch \(name) from the source phone.")
    }
    func sentTo(_ phone: String, _ path: String, _ name: String) -> String {
        t("Terkirim ke \(phone) \(path): \(name)", "Sent to \(phone) \(path): \(name)")
    }
    func sendFailed(_ name: String, _ path: String, _ err: String) -> String {
        t("Gagal mengirim \(name) ke \(path): \(err)", "Failed to send \(name) to \(path): \(err)")
    }
}

extension L10n {
    var searching: String { t("Mencari perangkat…", "Searching for device…") }
    func connectedTo(_ name: String) -> String { t("Terhubung: \(name)", "Connected: \(name)") }
    var disconnected: String { t("Terputus", "Disconnected") }
    func readFolderFailed(_ msg: String) -> String {
        t("Gagal membaca folder: \(msg)", "Failed to read folder: \(msg)")
    }
    var scanIncompleteTitle: String { t("Scan folder tidak lengkap", "Folder scan incomplete") }
    var scanIncompleteBody: String {
        t("Sebagian folder gagal dibaca, jadi daftar file bisa kurang. Mode Copy & Delete dibatalkan demi keamanan — periksa kabel/perangkat lalu coba lagi, atau pakai Copy saja.",
          "Some folders could not be read, so the file list may be incomplete. Copy & Delete was cancelled for safety — check the cable/device and retry, or use Copy only.")
    }
    var understood: String { t("Mengerti", "Got it") }
    var confirmDeleteTitle: String {
        t("Hapus dari Android setelah terverifikasi?", "Delete from Android after verification?")
    }
    var confirmCopyTitle: String { t("Salin ke folder tujuan?", "Copy to destination folder?") }
    func confirmBody(count: Int, size: String, delete: Bool) -> String {
        delete
        ? t("\(count) file · \(size) akan disalin, diverifikasi ukurannya, lalu dihapus dari perangkat. File yang gagal verifikasi, atau sudah ada di tujuan dengan ukuran sama, tidak dihapus.",
            "\(count) files · \(size) will be copied, size-verified, then deleted from the device. Files that fail verification, or already exist at the destination with the same size, are not deleted.")
        : t("\(count) file · \(size) akan disalin.", "\(count) files · \(size) will be copied.")
    }
    // Status job + log transfer
    var jobWaiting: String { t("menunggu", "waiting") }
    var jobCopying: String { t("menyalin…", "copying…") }
    func jobRetry(_ n: Int) -> String { "retry \(n)…" }
    var jobDone: String { t("selesai ✓", "done ✓") }
    var jobDoneDeleted: String { t("selesai ✓ + dihapus", "done ✓ + deleted") }
    var jobDoneDeleteFailed: String { t("selesai ✓ (hapus gagal)", "done ✓ (delete failed)") }
    var jobSkip: String { t("skip (sudah ada, tidak dihapus)", "skipped (exists, not deleted)") }
    var jobFailed: String { t("gagal", "failed") }
    var jobRenameFailed: String { t("gagal rename", "rename failed") }
    var jobSizeMismatch: String { t("ukuran tidak cocok", "size mismatch") }
    var transferCancelled: String { t("Transfer dibatalkan.", "Transfer cancelled.") }
    func skipLog(_ name: String) -> String {
        t("Skip \(name) — sudah ada & ukuran cocok; sumber TIDAK dihapus (isi belum terverifikasi).",
          "Skipped \(name) — already exists with matching size; source NOT deleted (content unverified).")
    }
    func doneLog(_ name: String, _ bytes: UInt64) -> String {
        t("Selesai \(name) (\(bytes) bytes, terverifikasi).", "Done \(name) (\(bytes) bytes, verified).")
    }
    func renameFailedLog(_ name: String, _ msg: String) -> String {
        t("Gagal rename \(name): \(msg)", "Rename failed \(name): \(msg)")
    }
    func sizeMismatchLog(_ name: String, _ got: UInt64, _ want: UInt64) -> String {
        t("Ukuran tidak cocok \(name): \(got) vs \(want).", "Size mismatch \(name): \(got) vs \(want).")
    }
    func failedAfterRetries(_ name: String, _ reason: String) -> String {
        t("Gagal \(name) setelah 3x percobaan: \(reason)",
          "Failed \(name) after 3 attempts: \(reason)")
    }
    var unknownMTPError: String {
        t("perangkat tidak memberi alasan (error MTP kosong)",
          "device gave no reason (empty MTP error)")
    }
    func transferSummary(success: Int, failed: Int, skipped: Int, deleted: Int, freed: UInt64) -> String {
        let freedText = ByteCountFormatter.string(fromByteCount: Int64(freed), countStyle: .file)
        return t("Ringkasan: \(success) sukses, \(failed) gagal, \(skipped) dilewati, \(deleted) terhapus dari Android (\(freedText) bebas).",
                 "Summary: \(success) succeeded, \(failed) failed, \(skipped) skipped, \(deleted) deleted from Android (\(freedText) freed).")
    }
    func emptyFolderDeleted(_ name: String) -> String {
        t("Folder kosong dihapus: \(name)", "Empty folder deleted: \(name)")
    }
    func folderKept(_ name: String) -> String {
        t("Folder \(name) tidak dihapus (masih ada isi).", "Folder \(name) kept (not empty).")
    }
    func deletedFromAndroid(_ name: String) -> String {
        t("Dihapus dari Android: \(name)", "Deleted from Android: \(name)")
    }
    func deleteFromAndroidFailed(_ name: String, _ reason: String) -> String {
        t("Gagal menghapus \(name) dari Android: \(reason)",
          "Failed to delete \(name) from Android: \(reason)")
    }

    var noDevice: String {
        t("Tidak ada perangkat MTP. Colok kabel data, unlock perangkat, pilih mode File Transfer.",
          "No MTP device found. Connect a data cable, unlock the device, and choose File Transfer mode.")
    }
    var openFailed: String {
        t("Perangkat terdeteksi tapi gagal dibuka. Tutup Photos/Image Capture, cabut-colok kabel, pastikan mode File Transfer aktif.",
          "Device detected but could not be opened. Quit Photos/Image Capture, reconnect the cable, and make sure File Transfer mode is active.")
    }
    var deviceNotConnected: String { t("perangkat tidak terhubung", "device not connected") }
}


extension L10n {
    var about: String { t("Tentang", "About") }
    var donate: String { t("Donasi", "Donate") }
    var close: String { t("Tutup", "Close") }
    var aboutTitle: String { "Android Offload Manager" }
    var aboutBody: String {
        t("Android Offload Manager adalah aplikasi macOS ringan dan andal yang dirancang khusus untuk mengosongkan memori HP Android serta mentransfer file antar-perangkat dengan mudah. Hubungkan via kabel USB standar (MTP) tanpa perlu mengaktifkan USB debugging atau mode developer/pengembang yang rumit. Pindahkan foto, video, dan dokumen ke Mac secara aman dengan teknologi salin terverifikasi (Verified Copy) sebelum menghapus file, atau transfer data antar-HP Android secara langsung dengan Mac sebagai jembatannya.",
          "Android Offload Manager is a lightweight, reliable macOS tool designed to seamlessly free up storage on your Android device and transfer files between devices. Connect via standard USB (MTP) without enabling USB debugging, developer mode, or complex ADB setup. Securely offload high-volume photos, videos, and documents to your Mac with verified copy-and-delete technology, or effortlessly transfer files between Android devices using your Mac as a bridge.")
    }
    var versionLine: String { t("Versi 1.1.0", "Version 1.1.0") }
    var donateTitle: String { t("Dukung pengembangan", "Support development") }
    var donateBody: String {
        t("App ini gratis. Kalau bermanfaat, donasi seikhlasnya lewat QR di bawah sangat membantu pengembangan berikutnya.",
          "This app is free. If it helps you, a voluntary donation via the QR codes below supports further development.")
    }
    var footer: String { "© \(Calendar.current.component(.year, from: Date())) Cmalf-Labs. All rights reserved." }
}


extension L10n {
    var checkUpdate: String { t("Cek Pembaruan", "Check for Updates") }
    var checkingUpdate: String { t("Mengecek pembaruan…", "Checking for updates…") }
    var upToDate: String { t("Sudah versi terbaru.", "You're up to date.") }
    func updateAvailable(_ v: String) -> String {
        t("Versi \(v) tersedia.", "Version \(v) is available.")
    }
    var downloadInstall: String { t("Unduh & Pasang", "Download & Install") }
    var downloading: String { t("Mengunduh pembaruan…", "Downloading update…") }
    func updateFailed(_ msg: String) -> String {
        t("Gagal mengecek pembaruan: \(msg)", "Update check failed: \(msg)")
    }
}


extension L10n {
    var updates: String { "Updates" }
    var openSourceNote: String {
        t("Aplikasi ini open source dan tersedia di GitHub:",
          "This application is open source and can be found on GitHub:")
    }
    var contributors: String { t("Kontributor", "Contributors") }
    var creator: String { t("Pembuat", "Creator") }
    var destFolderFailed: String {
        t("folder tujuan gagal dibuat", "destination folder could not be created")
    }
    var systemInfo: String { t("Informasi Sistem", "System Information") }
}

extension L10n {
    var jobConflict: String { t("konflik tujuan (tidak ditimpa)", "destination conflict (not overwritten)") }
    var jobCancelled: String { t("dibatalkan", "cancelled") }
    func renamedLog(_ original: String, _ renamed: String) -> String {
        t("Nama tujuan \(original) sudah dipakai — disimpan sebagai \(renamed) (tidak menimpa).",
          "Destination name \(original) already taken — saved as \(renamed) (no overwrite).")
    }
    var destCheckFailed: String {
        t("isi folder tujuan tidak bisa dibaca, pengiriman dilewati demi keamanan",
          "destination folder could not be read, send skipped for safety")
    }
    func symlinkLog(_ path: String) -> String {
        t("Tujuan \(path) melewati symlink — dilewati demi keamanan.",
          "Destination \(path) passes through a symlink — skipped for safety.")
    }
    func renameNote(_ n: Int) -> String {
        t("\n\n\(n) file namanya sudah dipakai di tujuan (sudah ada beda ukuran / tabrakan nama) — akan disimpan otomatis dengan nama baru \"nama (1)\" dan seterusnya, tanpa menimpa file yang ada.",
          "\n\n\(n) files have names already taken at the destination (existing different size / name collision) — they will be saved automatically as \"name (1)\" and so on, without overwriting existing files.")
    }
    func symlinkNote(_ n: Int) -> String {
        t("\n\n\(n) file tujuannya melewati symlink — akan dilewati demi keamanan dan sumbernya tidak dihapus.",
          "\n\n\(n) files whose destination passes through a symlink will be skipped for safety and their sources not deleted.")
    }
    var sessionChanged: String {
        t("Sesi perangkat berubah — transfer dibatalkan demi keamanan.",
          "Device session changed — transfer cancelled for safety.")
    }
    var updateBadResponse: String { t("Respons GitHub tidak terbaca", "Unreadable GitHub response") }
    func updateAssetMissing(_ tag: String) -> String {
        t("Asset AndroidOffloadManager.zip/.dmg tidak ditemukan di rilis \(tag)",
          "AndroidOffloadManager.zip/.dmg asset not found in release \(tag)")
    }
    var updateDownloadFailed: String { t("Unduhan gagal", "Download failed") }
    var updateMountFailed: String { t("Mount DMG gagal", "Failed to mount DMG") }
    var updateExtractFailed: String { t("Ekstrak zip gagal", "Failed to extract zip") }
    var updateAppNotFound: String {
        t("File .app tidak ditemukan di dalam arsip", "No .app found in the archive")
    }
    var updateVerifyFailed: String {
        t("Verifikasi app pembaruan gagal (identitas/versi/arsitektur/codesign).",
          "Update app verification failed (identity/version/architecture/codesign).")
    }
    var updateBadURL: String { t("URL unduhan pembaruan tidak valid", "Invalid update download URL") }
}

extension L10n {
    var skipCache: String {
        t("Lewati folder cache (.thumbnails)", "Skip cache folders (.thumbnails)")
    }
    func cacheSkipped(_ n: Int) -> String {
        t("\(n) file cache .thumbnails dilewati (tidak di-backup, tidak dihapus).",
          "\(n) .thumbnails cache files skipped (not backed up, not deleted).")
    }
    var estimated: String { t("perkiraan", "estimated") }
    var failedOnly: String { t("Gagal saja", "Failed only") }
    var exportLog: String { t("Ekspor Log…", "Export Log…") }
    var searchLog: String { t("Cari di log", "Search log") }
    var retryFailed: String { t("Coba Lagi yang Gagal", "Retry Failed") }
    func progressLine(files: String, bytes: String) -> String {
        t("File \(files) · \(bytes)", "Files \(files) · \(bytes)")
    }
    func speedEta(speed: String, eta: String?) -> String {
        if let eta { return t("\(speed) · sisa ±\(eta)", "\(speed) · ±\(eta) left") }
        return speed
    }
    func summaryLine(success: Int, failed: Int, skipped: Int, deleted: Int, freed: String) -> String {
        t("\(success) sukses · \(failed) gagal · \(skipped) dilewati · \(deleted) terhapus (\(freed) bebas)",
          "\(success) done · \(failed) failed · \(skipped) skipped · \(deleted) deleted (\(freed) freed)")
    }
}

extension L10n {
    var clearLog: String { t("Bersihkan Log", "Clear Log") }
    var clearQueue: String { t("Bersihkan Antrean", "Clear Queue") }
    var internalStorage: String { t("Penyimpanan Internal", "Internal Storage") }
    var colName: String { t("Nama", "Name") }
    var colSize: String { t("Ukuran", "Size") }
    var colModified: String { t("Diubah", "Modified") }
}

extension L10n {
    func includedFrom(_ name: String) -> String {
        t("termasuk dari \(name)", "included via \(name)")
    }
}

extension L10n {
    var scanning: String { t("Memindai file…", "Scanning files…") }
}

extension L10n {
    var finishing: String {
        t("Menyelesaikan (hapus folder kosong + refresh storage)…",
          "Finishing (removing empty folders + refreshing storage)…")
    }
}

extension L10n {
    func allDevicesInUse(_ n: Int) -> String {
        t("Tidak ada perangkat lain yang bisa dihubungkan: \(n) perangkat terdeteksi dan semuanya sudah dipakai tab lain. Colok HP kedua lewat USB, aktifkan mode Transfer File, lalu klik Connect lagi.",
          "No other device available to connect: \(n) device(s) detected and all are already in use by the other tab. Plug in a second phone via USB, enable File Transfer mode, then click Connect again.")
    }
}
