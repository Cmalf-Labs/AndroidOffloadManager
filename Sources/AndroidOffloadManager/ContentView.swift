import SwiftUI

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
            drawerButton(.log, label: "\(root.l.log) (\(state.log.count))",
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
                Text(which == .log ? "\(root.l.log) (\(state.log.count))"
                                   : "\(root.l.queue) (\(state.transfer.jobs.count))")
                    .font(.headline)
                Spacer()
                Button { drawer = nil } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            if which == .log {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(state.log.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                List(state.transfer.jobs) { job in
                    HStack {
                        Text(job.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(job.state).foregroundStyle(.secondary)
                    }
                }
                .listStyle(.plain)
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
                        Text("\(root.l.freeOf) \(formatBytes(info.freeSpace)) \(root.l.of) \(formatBytes(info.maxCapacity))")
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

    // MARK: Browser — ruang fleksibel terbesar
    private var browser: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button { state.goRoot() } label: { Image(systemName: "house") }
                        .disabled(state.pathStack.isEmpty)
                    Button { state.goUp() } label: { Image(systemName: "chevron.up") }
                        .disabled(state.pathStack.isEmpty)
                    Text(state.currentPath)
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(1).truncationMode(.head)
                    Spacer()
                    if !state.selection.isEmpty {
                        Button("\(root.l.clearSelection) (\(state.selection.count))") {
                            state.selection = [:]
                        }
                        .buttonStyle(.link)
                    }
                    Text("\(state.entries.count) \(root.l.items)").foregroundStyle(.secondary)
                }
                List(state.entries) { entry in
                    HStack {
                        Toggle("", isOn: Binding(
                            get: { state.selectedIDs.contains(entry.id) },
                            set: { on in state.toggleSelection(entry, on: on) }))
                        .toggleStyle(.checkbox).labelsHidden()
                        Image(systemName: entry.isFolder ? "folder.fill" : "doc")
                            .foregroundStyle(entry.isFolder ? .blue : .secondary)
                        Text(entry.name).lineLimit(1)
                        Spacer()
                        if !entry.isFolder {
                            Text(formatBytes(entry.size))
                                .foregroundStyle(.secondary).monospacedDigit()
                        }
                        if entry.isFolder {
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { if entry.isFolder { state.openFolder(entry) } }
                }
            }
            .padding(4)
        }
        .frame(maxHeight: .infinity)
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
                        Toggle(root.l.deleteAfter, isOn: $state.deleteAfterCopy)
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
                        ProgressView(value: state.transfer.currentProgress).frame(width: 160)
                        Button(root.l.cancel) { state.transfer.cancel() }
                    } else {
                        if mode == .phoneToPhone {
                            Button(root.l.sendOther) { root.sendToOtherPhone() }
                                .disabled(state.selection.isEmpty
                                          || root.sessions[1 - root.activeTab].info == nil)
                                .keyboardShortcut(.defaultAction)
                        } else {
                            Button(state.deleteAfterCopy ? root.l.copyDelete : root.l.copy) { confirmAndStart() }
                                .disabled(state.destination == nil || state.selection.isEmpty)
                                .keyboardShortcut(.defaultAction)
                        }
                    }
                }
            }
            .padding(4)
        }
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
            drawer = .queue
            state.startTransfer(collected: collected, folders: folders)
        }
    }

    private func usedFraction(_ info: MTPDevice.Info) -> Double {
        guard info.maxCapacity > 0 else { return 0 }
        return Double(info.maxCapacity - info.freeSpace) / Double(info.maxCapacity)
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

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
