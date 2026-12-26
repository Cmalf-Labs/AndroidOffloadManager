import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var root: RootState
    @State private var showSettings = false
    @StateObject private var updater = UpdateChecker()

    var body: some View {
        if let mode = root.mode {
            mainView(mode: mode)
        } else {
            modePicker
        }
    }

    private var modePicker: some View {
        VStack(spacing: 24) {
            VStack(spacing: 14) {
                AppIconView(size: 96)
                Text("Android Offload Manager").font(.system(size: 34, weight: .bold, design: .rounded))
            }
            Text(root.l.pickModeTitle)
                .foregroundStyle(.secondary)
            Picker("", selection: $root.lang) {
                ForEach(Lang.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 280)
            HStack(spacing: 20) {
                ModeCardView(icon: "iphone.and.arrow.forward",
                             title: root.l.modeBackup,
                             subtitle: root.l.modeBackupSub,
                             tint: Color(red: 0.10, green: 0.45, blue: 0.95)) {
                    root.mode = .backup
                }
                ModeCardView(icon: "iphone.gen3.radiowaves.left.and.right",
                             title: root.l.modePhone,
                             subtitle: root.l.modePhoneSub,
                             tint: Color(red: 0.24, green: 0.78, blue: 0.35)) {
                    root.mode = .phoneToPhone
                }
            }
            Button { showSettings = true } label: {
                Text(root.l.about)
                    .padding(.horizontal, 16).padding(.vertical, 7)
                    .background(Capsule().fill(.ultraThinMaterial)
                        .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1)))
            }
            .buttonStyle(.plain)
            footer
        }
        .padding(32)
        .frame(minWidth: 720, maxWidth: .infinity, minHeight: 520, maxHeight: .infinity)
        .background(GlossyBackground())
        .sheet(isPresented: $showSettings) {
            SettingsView(updater: updater).environmentObject(root)
        }
        .onAppear { updater.check() }
        .alert(updateAlertTitle, isPresented: updateAlertBinding) {
            if case .available(let version, _, let url) = updater.state {
                Button(root.l.downloadInstall) { updater.downloadAndInstall(from: url, version: version) }
            }
            Button(root.l.close, role: .cancel) { updater.state = .idle }
        }
    }

    private var updateAlertTitle: String {
        if case .available(let version, _, _) = updater.state {
            return root.l.updateAvailable(version)
        }
        return ""
    }

    private var updateAlertBinding: Binding<Bool> {
        Binding(get: {
            if case .available = updater.state { return !showSettings }
            return false
        }, set: { presented in
            // M11: menutup alert (termasuk Esc) mengosongkan state.
            if !presented, case .available = updater.state { updater.state = .idle }
        })
    }

    private var footer: some View {
        Text(root.l.footer)
            .font(.caption).foregroundStyle(.secondary)
    }

    private func mainView(mode: RootState.Mode) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button { root.mode = nil } label: {
                    Label(mode == .backup ? root.l.modeBackup : root.l.modePhone,
                          systemImage: "chevron.left")
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(.ultraThinMaterial)
                            .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1)))
                }
                .buttonStyle(.plain)
                Picker("", selection: $root.activeTab) {
                    Text(root.sessions[0].info?.name ?? "Device 1").tag(0)
                    Text(root.sessions[1].info?.name ?? "Device 2").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 360)
                Spacer()
                Text(root.l.detected(root.detected))
                    .font(.caption).foregroundStyle(.secondary)
                Button(root.l.refresh) { root.refreshDetected() }
                    .disabled(root.anyTransferActive)
                Button(root.l.about) { showSettings = true }
            }
            .padding(.horizontal, 16).padding(.top, 12)
            SessionView(state: root.sessions[root.activeTab], root: root, mode: mode)
            footer.padding(.bottom, 8)
        }
        .background(GlossyBackground())
        .sheet(isPresented: $showSettings) {
            SettingsView(updater: updater).environmentObject(root)
        }
        .alert(updateAlertTitle, isPresented: updateAlertBinding) {
            if case .available(let version, _, let url) = updater.state {
                Button(root.l.downloadInstall) { updater.downloadAndInstall(from: url, version: version) }
            }
            Button(root.l.close, role: .cancel) { updater.state = .idle }
        }
        .onAppear { root.refreshDetected() }
    }
}

struct SessionView: View {
    @ObservedObject var state: Session
    @ObservedObject var root: RootState
    var mode: RootState.Mode
    enum Drawer { case log, queue }
    @State private var drawer: Drawer?
    @State private var failedOnly = false
    @State private var logSearch = ""
    @State private var progressDismissed = false

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                header
                if state.info != nil {
                    browser
                    transferBar
                } else {
                    emptyState
                }
                drawerBar
            }
            .padding(16)
            if let drawer {
                drawerPanel(drawer)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: drawer)
        .frame(minWidth: 720, minHeight: 520)
    }

    // MARK: Drawer overlay — log/antrean melayang, browser tidak menyusut
    private var drawerBar: some View {
        HStack(spacing: 10) {
            drawerButton(.log, label: "\(root.l.log) (\(state.logTotal))",
                         icon: "list.bullet.rectangle")
            if !state.transfer.jobs.isEmpty {
                drawerButton(.queue,
                             label: "\(root.l.queue) (\(state.transfer.jobs.count))",
                             icon: "arrow.up.arrow.down.circle")
            }
            Spacer()
        }
    }

    private func drawerButton(_ which: Drawer, label: String, icon: String) -> some View {
        Button { drawer = (drawer == which) ? nil : which } label: {
            Label(label, systemImage: icon)
                .font(.callout)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule()
                    .fill(drawer == which ? Color.accentColor.opacity(0.25)
                                          : Color.primary.opacity(0.06))
                    .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1)))
        }
        .buttonStyle(.plain)
    }

    private func drawerPanel(_ which: Drawer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(which == .log ? "\(root.l.log) (\(state.logTotal))"
                                   : "\(root.l.queue) (\(state.transfer.jobs.count))")
                    .font(.headline)
                Spacer()
                Button { drawer = nil } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 10) {
                Toggle(root.l.failedOnly, isOn: $failedOnly)
                    .toggleStyle(.checkbox)
                if which == .log {
                    TextField(root.l.searchLog, text: $logSearch)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                    Spacer()
                    Button(root.l.clearLog) { state.clearLog() }
                    Button(root.l.exportLog) { exportLog() }
                } else {
                    Spacer()
                    Button(root.l.clearQueue) { state.transfer.reset(); drawer = nil }
                        .disabled(state.transfer.isRunning)
                    Text(root.l.summaryLine(success: state.transfer.successCount,
                                            failed: state.transfer.failedCount,
                                            skipped: state.transfer.skippedCount,
                                            deleted: state.transfer.deletedCount,
                                            freed: formatBytes(state.transfer.freedBytes)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if which == .log {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(filteredLog.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ScrollViewReader { proxy in
                    List(filteredJobs) { job in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(job.name).lineLimit(1).truncationMode(.middle)
                                if let detail = job.detail {
                                    Text(detail).font(.caption)
                                        .foregroundStyle(job.isFailed ? Color.red : Color.secondary)
                                        .lineLimit(2)
                                }
                            }
                            Spacer()
                            Text(formatBytes(job.size))
                                .foregroundStyle(.secondary).monospacedDigit()
                            Text(job.state)
                                .foregroundStyle(job.isFailed ? Color.red : Color.secondary)
                        }
                        .id(job.id)
                    }
                    .listStyle(.plain)
                    .onChange(of: state.transfer.currentJobID) { _, id in
                        if let id, !failedOnly {
                            withAnimation { proxy.scrollTo(id, anchor: .center) }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(height: 240)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.primary.opacity(0.14), lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 20, y: -6)
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 52)
    }

    private var filteredLog: [String] {
        var lines = state.log
        if failedOnly {
            lines = lines.filter {
                $0.localizedCaseInsensitiveContains("gagal")
                    || $0.localizedCaseInsensitiveContains("failed")
            }
        }
        if !logSearch.isEmpty {
            lines = lines.filter { $0.localizedCaseInsensitiveContains(logSearch) }
        }
        return lines
    }

    private var filteredJobs: [TransferManager.Job] {
        failedOnly ? state.transfer.jobs.filter(\.isFailed) : state.transfer.jobs
    }

    private func exportLog() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "AndroidOffloadManager-log.txt"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            try? state.logText.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    // MARK: Header ringkas: nama HP + storage + tombol, satu blok
    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: state.info == nil ? "iphone.slash" : "iphone")
                .font(.title)
                .foregroundStyle(state.info == nil ? Color.secondary : Color.green)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.info?.name ?? "Android Offload Manager")
                    .font(.title3).bold()
                if let info = state.info {
                    HStack(spacing: 8) {
                        ProgressView(value: usedFraction(info)).frame(width: 140)
                        Text("\(root.l.freeOf) \(formatBytes(state.displayFreeSpace)) \(root.l.of) \(formatBytes(info.maxCapacity))"
                             + (state.transfer.isRunning && state.freedEstimate > 0
                                ? " (\(root.l.estimated))" : ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text(state.statusText).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if state.isBusy { ProgressView().controlSize(.small) }
            Button(state.info == nil ? root.l.connect : root.l.disconnect) {
                state.info == nil ? root.connectSession(state) : state.disconnect()
            }
            .disabled(state.transfer.isRunning || root.isSending)
            .keyboardShortcut(.defaultAction)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "cable.connector")
                .font(.system(size: 44)).foregroundStyle(.secondary)
            Text(root.l.emptyHint)
                .font(.headline)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(root.l.steps(phoneToPhone: mode == .phoneToPhone).enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(i + 1)")
                            .font(.caption).bold()
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Color.accentColor.opacity(0.25)))
                        Text(step).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: 460, alignment: .leading)
            Label(root.l.safetyNote, systemImage: "checkmark.shield")
                .font(.callout).foregroundStyle(.green)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Browser — sidebar folder akar + kolom Nama/Ukuran/Diubah
    private var browser: some View {
        GroupBox {
            HStack(alignment: .top, spacing: 0) {
                // Di root sidebar disembunyikan: tabel utama sudah berisi
                // folder yang sama persis, dobel hanya bikin ambigu.
                if !state.pathStack.isEmpty {
                    sidebar
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Divider()
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Button { state.goRoot() } label: { Image(systemName: "house") }
                            .disabled(state.pathStack.isEmpty)
                        Button { state.goUp() } label: { Image(systemName: "chevron.up") }
                            .disabled(state.pathStack.isEmpty)
                        Text(state.currentPath)
                            .font(.system(.callout, design: .monospaced))
                            .lineLimit(1).truncationMode(.head)
                        if state.isBusy {
                            ProgressView().controlSize(.small)
                        }
                        Spacer()
                        if !state.selection.isEmpty {
                            Button("\(root.l.clearSelection) (\(state.selection.count))") {
                                state.selection = [:]
                            }
                            .buttonStyle(.link)
                        }
                        Text("\(state.entries.count) \(root.l.items)").foregroundStyle(.secondary)
                    }
                    columnHeader
                    List(state.sortedEntries) { entry in
                        HStack(spacing: 8) {
                            let inherited = state.inheritedFromName != nil
                                && !state.selectedIDs.contains(entry.id)
                            Toggle("", isOn: Binding(
                                get: { inherited || state.selectedIDs.contains(entry.id) },
                                set: { on in state.toggleSelection(entry, on: on) }))
                            .toggleStyle(.checkbox).labelsHidden()
                            .disabled(inherited)
                            .opacity(inherited ? 0.45 : 1)
                            Image(systemName: entry.isFolder ? "folder.fill" : "doc")
                                .foregroundStyle(entry.isFolder ? .blue : .secondary)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(entry.name).lineLimit(1).truncationMode(.middle)
                                if inherited, let from = state.inheritedFromName {
                                    Text(root.l.includedFrom(from))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text(entry.isFolder ? "—" : formatBytes(entry.size))
                                .foregroundStyle(.secondary).monospacedDigit()
                                .frame(width: 90, alignment: .trailing)
                            Text(entry.modified.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(.secondary)
                                .frame(width: 150, alignment: .trailing)
                            Image(systemName: "chevron.right")
                                .foregroundStyle(entry.isFolder ? Color.secondary : Color.clear)
                                .frame(width: 12)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { if entry.isFolder { state.openFolder(entry) } }
                    }
                }
                .padding(.leading, state.pathStack.isEmpty ? 0 : 10)
            }
            .animation(.easeInOut(duration: 0.22), value: state.pathStack.isEmpty)
            .padding(4)
        }
        .frame(maxHeight: .infinity)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            sidebarRow(icon: "internaldrive", name: root.l.internalStorage,
                       active: state.pathStack.isEmpty) { state.goRoot() }
            ForEach(state.rootEntries.filter(\.isFolder)) { entry in
                HStack(spacing: 2) {
                    Toggle("", isOn: Binding(
                        get: { state.selectedIDs.contains(entry.id) },
                        set: { on in state.toggleRootSelection(entry, on: on) }))
                    .toggleStyle(.checkbox).labelsHidden()
                    sidebarRow(icon: "folder.fill", name: entry.name,
                               active: state.pathStack.first?.id == entry.id) {
                        state.openRootFolder(entry)
                    }
                }
            }
            Spacer()
        }
        .frame(width: 180, alignment: .leading)
        .padding(.trailing, 8)
    }

    private func sidebarRow(icon: String, name: String, active: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .foregroundStyle(active ? Color.accentColor : Color.secondary)
                    .frame(width: 18)
                Text(name).lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7)
                .fill(active ? Color.accentColor.opacity(0.18) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var columnHeader: some View {
        HStack(spacing: 8) {
            Spacer().frame(width: 20 + 18)
            sortButton(root.l.colName, key: .name)
                .frame(maxWidth: .infinity, alignment: .leading)
            sortButton(root.l.colSize, key: .size)
                .frame(width: 90, alignment: .trailing)
            sortButton(root.l.colModified, key: .modified)
                .frame(width: 150, alignment: .trailing)
            Spacer().frame(width: 12)
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }

    private func sortButton(_ title: String, key: Session.SortKey) -> some View {
        Button { state.toggleSort(key) } label: {
            HStack(spacing: 3) {
                Text(title)
                if state.sortKey == key {
                    Image(systemName: state.sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Transfer bar + jobs hide/show
    private var transferBar: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                if mode == .backup {
                    HStack {
                        Button(root.l.pickDestination) { pickDestination() }
                        Text(state.destination?.path ?? root.l.noDestination)
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle(root.l.skipCache, isOn: $state.skipCacheFolders)
                                .disabled(state.transfer.isRunning)
                            Toggle(root.l.deleteAfter, isOn: $state.deleteAfterCopy)
                        }
                    }
                } else {
                    HStack {
                        Image(systemName: "arrow.right.circle")
                        Text(root.l.targetFolder(root.sessions[1 - root.activeTab].info?.name ?? root.l.otherPhone, root.sessions[1 - root.activeTab].currentPath))
                            .foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                    }
                }
                HStack {
                    Text(state.selection.isEmpty
                         ? root.l.selectHint
                         : root.l.selectedCount(state.selection.count))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if state.transfer.isRunning {
                        Button(root.l.cancel) { state.transfer.cancel() }
                    } else {
                        if mode == .phoneToPhone && root.isSending {
                            HStack(spacing: 7) {
                                ProgressView().controlSize(.small)
                                Text(root.l.scanning).foregroundStyle(.secondary)
                            }
                        } else if mode == .phoneToPhone {
                            Button(root.l.sendOther) { root.sendToOtherPhone() }
                                .disabled(state.selection.isEmpty
                                          || root.sessions[1 - root.activeTab].info == nil)
                                .keyboardShortcut(.defaultAction)
                        } else if state.isScanning {
                            HStack(spacing: 7) {
                                ProgressView().controlSize(.small)
                                Text(root.l.scanning).foregroundStyle(.secondary)
                            }
                        } else {
                            Button(state.deleteAfterCopy ? root.l.copyDelete : root.l.copy) { confirmAndStart() }
                                .disabled(state.destination == nil || state.selection.isEmpty)
                                .keyboardShortcut(.defaultAction)
                        }
                    }
                }
                if mode == .backup && state.transfer.totalFiles > 0 && !progressDismissed {
                    progressPanel
                }
            }
            .padding(4)
        }
    }

    private var progressPanel: some View {
        let tr = state.transfer
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text("\(Int((tr.overallProgress * 100).rounded()))%")
                    .font(.title3).bold().monospacedDigit()
                ProgressView(value: tr.overallProgress)
                if !tr.isRunning && tr.failedCount > 0 {
                    Button(root.l.retryFailed) { state.retryFailed(); drawer = .queue }
                }
                if !tr.isRunning {
                    Button { progressDismissed = true } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 10) {
                Text(root.l.progressLine(
                    files: "\(tr.doneFiles)/\(tr.totalFiles)",
                    bytes: "\(formatBytes(min(tr.processedBytes + tr.currentSent, tr.totalBytes))) / \(formatBytes(tr.totalBytes))"))
                    .monospacedDigit()
                if tr.isRunning {
                    Text(root.l.speedEta(
                        speed: formatBytes(UInt64(max(tr.speedBps, 0))) + "/s",
                        eta: tr.etaSeconds.map(formatDuration)))
                        .foregroundStyle(.secondary).monospacedDigit()
                } else {
                    Text(root.l.summaryLine(success: tr.successCount, failed: tr.failedCount,
                                            skipped: tr.skippedCount, deleted: tr.deletedCount,
                                            freed: formatBytes(tr.freedBytes)))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .font(.caption)
            if tr.isRunning && tr.doneFiles >= tr.totalFiles && tr.totalFiles > 0 {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text(root.l.finishing).font(.caption).foregroundStyle(.secondary)
                }
            } else if tr.isRunning && !tr.currentName.isEmpty {
                Text(tr.currentName)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total)d" }
        if total < 3600 { return "\(total / 60)m \(total % 60)d" }
        return "\(total / 3600)j \((total % 3600) / 60)m"
    }

    private func pickDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK { state.destination = panel.url }
    }

    @State private var isConfirming = false

    private func confirmAndStart() {
        guard !isConfirming, !state.transfer.isRunning, !state.isBusy else { return }
        isConfirming = true
        Task { @MainActor in
            defer { isConfirming = false }
            let (collected, folders, scanOK) = await state.scanSelection()
            if !scanOK && state.deleteAfterCopy {
                let alert = NSAlert()
                alert.messageText = root.l.scanIncompleteTitle
                alert.informativeText = root.l.scanIncompleteBody
                alert.addButton(withTitle: root.l.understood)
                alert.runModal()
                return
            }
            guard !collected.isEmpty else { return }
            let total = collected.reduce(UInt64(0)) { $0 + $1.entry.size }
            let alert = NSAlert()
            alert.messageText = state.deleteAfterCopy
                ? root.l.confirmDeleteTitle : root.l.confirmCopyTitle
            var body = root.l.confirmBody(count: collected.count, size: formatBytes(total), delete: state.deleteAfterCopy)
            if let destination = state.destination {
                // Perkiraan jumlah rename otomatis + skip symlink, mengikuti
                // aturan TransferManager: kemunculan pertama path yang
                // bertabrakan memakai nama asli (kecuali tujuan lama beda
                // ukuran), berikutnya di-rename; ukuran sama = skip.
                var seen: Set<String> = []
                var renames = 0
                var symlinks = 0
                for item in collected {
                    if TransferManager.destinationHasSymlink(base: destination, relativePath: item.relativePath) {
                        symlinks += 1
                        continue
                    }
                    let key = item.relativePath.lowercased()
                    let claimed = seen.contains(key)
                    seen.insert(key)
                    if claimed { renames += 1; continue }
                    let dest = destination.appendingPathComponent(item.relativePath)
                    guard let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path)
                    else { continue }
                    let existing = (attrs[.size] as? NSNumber)?.uint64Value
                    let sameSizeSkip = item.entry.size > 0 && existing == item.entry.size
                        && attrs[.type] as? FileAttributeType == .typeRegular
                    if !sameSizeSkip { renames += 1 }
                }
                if renames > 0 { body += root.l.renameNote(renames) }
                if symlinks > 0 { body += root.l.symlinkNote(symlinks) }
            }
            alert.informativeText = body
            alert.addButton(withTitle: state.deleteAfterCopy ? root.l.copyDelete : root.l.copy)
            alert.addButton(withTitle: root.l.cancel)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            progressDismissed = false
            drawer = .queue
            state.startTransfer(collected: collected, folders: folders)
        }
    }

    private func usedFraction(_ info: MTPDevice.Info) -> Double {
        guard info.maxCapacity > 0 else { return 0 }
        return Double(info.maxCapacity - state.displayFreeSpace) / Double(info.maxCapacity)
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}


/// Kartu mode interaktif: hover menyalakan glossy berwarna khas
/// (biru Finder / hijau Android) seperti kartu CleanMyMac.
struct ModeCardView: View {
    let icon: String
    let title: String
    let subtitle: String
    let tint: Color
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            VStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 44))
                    .foregroundStyle(LinearGradient(colors: [tint, tint.opacity(0.65)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing))
                    .shadow(color: tint.opacity(hovering ? 0.55 : 0), radius: 12)
                Text(title).font(.title3).bold()
                Text(subtitle).font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(width: 250, height: 200)
            .background(
                // Obsidian Glass: base #141A23 72% + blur,
                // hover #1E2A3A 88% + border sky + top sheen tipis.
                // Light Mode memakai padanan terangnya supaya tetap terbaca.
                RoundedRectangle(cornerRadius: 20)
                    .fill(.ultraThinMaterial)
                    .overlay(RoundedRectangle(cornerRadius: 20)
                        .fill(scheme == .dark
                              ? (hovering ? Color(red: 0x1E/255, green: 0x2A/255, blue: 0x3A/255).opacity(0.88)
                                          : Color(red: 0x14/255, green: 0x1A/255, blue: 0x23/255).opacity(0.72))
                              : (hovering ? Color.white.opacity(0.72)
                                          : Color.white.opacity(0.45))))
                    .overlay(RoundedRectangle(cornerRadius: 20)
                        .fill(LinearGradient(colors: [tint.opacity(hovering ? 0.22 : 0.05),
                                                      tint.opacity(hovering ? 0.08 : 0.02)],
                                             startPoint: .topLeading,
                                             endPoint: .bottomTrailing)))
                    .overlay(alignment: .top) {
                        // top sheen tipis saat hover
                        LinearGradient(colors: [Color.white.opacity(hovering ? 0.20 : 0), .clear],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                    }
                    .overlay(RoundedRectangle(cornerRadius: 20)
                        .stroke(hovering
                                ? Color(red: 125/255, green: 211/255, blue: 252/255).opacity(0.45)
                                : Color.primary.opacity(0.10),
                                lineWidth: hovering ? 1.4 : 1))
                    .shadow(color: tint.opacity(hovering ? 0.40 : 0.10),
                            radius: hovering ? 22 : 12, y: hovering ? 10 : 6)
            )
            .scaleEffect(hovering ? 1.025 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.18), value: hovering)
    }
}
