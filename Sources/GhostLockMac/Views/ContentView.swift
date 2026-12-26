import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var adb: ADBService
    @State private var terminalInput = ""
    @FocusState private var terminalFocused: Bool
    @State private var showingFileImporter = false
    @State private var showingAddDevice = false
    @State private var showingRemote = false
    @State private var manualIPAddress = ""

    var body: some View {
        NavigationSplitView {
            deviceSidebar
        } detail: {
            VStack(spacing: 0) {
                actionBar
                Divider()
                terminal
            }
        }
        .onAppear {
            NSApp.activate(ignoringOtherApps: true)
            adb.refreshDevices()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                terminalFocused = true
                if let window = NSApp.keyWindow ?? NSApp.windows.first {
                    window.makeKeyAndOrderFront(nil)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    terminalFocused = true
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
        .fileImporter(isPresented: $showingFileImporter,
                      allowedContentTypes: [UTType(filenameExtension: "apk") ?? .data],
                      allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                adb.sideload(url: url)
            }
        }
        .task {
            adb.refreshDevices()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                adb.refreshDevices()
            }
        }
        .sheet(isPresented: $showingAddDevice) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Connect to ADB Device")
                    .font(.headline)
                TextField("IP address or IP:port", text: $manualIPAddress)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        adb.connect(address: manualIPAddress)
                        showingAddDevice = false
                        manualIPAddress = ""
                    }
                HStack {
                    Spacer()
                    Button("Cancel") {
                        showingAddDevice = false
                        manualIPAddress = ""
                    }
                    Button("Connect") {
                        adb.connect(address: manualIPAddress)
                        showingAddDevice = false
                        manualIPAddress = ""
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(manualIPAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 380)
        }
    }

    private var deviceSidebar: some View {
        List(selection: $adb.selectedSerial) {
            Section("Devices") {
                ForEach(adb.devices) { device in
                    Label {
                        VStack(alignment: .leading) {
                            Text(device.isFireTV ? device.displayName : device.id)
                                .font(.headline)
                            Text(device.displayName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: device.isFireTV ? "tv.fill" :
                              (device.state == "device" ? "rectangle.connected.to.line.below" : "iphone"))
                    }
                    .tag(device.id)
                }
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 230)
        .toolbar {
            HStack(spacing: 4) {
                Button { adb.searchNetwork() } label: {
                    if adb.isScanning {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Search Network", systemImage: "wifi")
                    }
                }
                .disabled(adb.isScanning)

                Button { showingAddDevice = true } label: {
                    Label("Add Device", systemImage: "plus")
                }

                Button { adb.refreshDevices() } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
        }
    }

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("GhostLock Controller")
                    .font(.title3.bold())
                Spacer()
                Button {
                    adb.refreshDevices()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }

                Button {
                    if adb.isRootRunning {
                        adb.stopRoot()
                    } else {
                        adb.rootDevice()
                        terminalFocused = true
                    }
                } label: {
                    Label(adb.isRootRunning ? "Stop Root" : "Root TV",
                          systemImage: adb.isRootRunning ? "stop.fill" : "bolt.shield")
                }
                .disabled(adb.selectedSerial.isEmpty && !adb.isRootRunning)
                .tint(.red)
            }

            HStack {
                Button {
                    showingFileImporter = true
                } label: {
                    Label("Sideload APK", systemImage: "tray.and.arrow.down")
                }
                .disabled(adb.selectedSerial.isEmpty || adb.isBusy)

                Button("Developer Settings") {
                    adb.setDeveloperSettings()
                }
                .disabled(adb.selectedSerial.isEmpty)

                Button {
                    showingRemote = true
                } label: {
                    Label("Remote", systemImage: "appletvremote.gen4")
                }
                .disabled(adb.selectedSerial.isEmpty)
            }

            HStack {
                Button {
                    adb.openShell()
                    terminalFocused = true
                } label: {
                    Label(adb.isShellRunning ? "Shell Open" : "Open Shell", systemImage: "terminal")
                }
                .disabled(adb.selectedSerial.isEmpty)

                if adb.isShellRunning {
                    Button("Close Shell") { adb.stopShell() }
                }

                Spacer()

                if !adb.selectedSerial.isEmpty {
                    Label(adb.selectedSerial, systemImage: "network")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .popover(isPresented: $showingRemote, arrowEdge: .top) {
            fireTVRemote
                .padding(16)
        }
    }

    private var terminal: some View {
        ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Terminal")
                        .font(.headline)
                    Spacer()
                    if adb.isShellRunning {
                        Label("ADB Shell", systemImage: "terminal.fill")
                            .foregroundStyle(.green)
                            .font(.caption)
                    }
                    Button("Clear") { adb.clearOutput() }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                Divider()

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(adb.output.enumerated()), id: \.offset) { item in
                                Text(item.element)
                                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                                    .id(item.offset)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 12)
                        .padding(.bottom, 82)
                    }
                    .background(Color(nsColor: .textBackgroundColor))
                    .onChange(of: adb.output.count) { _ in
                        if let last = adb.output.indices.last {
                            proxy.scrollTo(last, anchor: .bottom)
                        }
                    }
                    .onTapGesture { terminalFocused = true }
                }
            }

            HStack(spacing: 10) {
                Image(systemName: "terminal")
                    .foregroundStyle(.secondary)

                TerminalInputField(text: $terminalInput, placeholder: "Type a root or ADB command…") {
                    submitTerminalInput()
                }

                Button {
                    submitTerminalInput()
                } label: {
                    Image(systemName: "arrow.turn.down.left")
                        .font(.system(size: 13, weight: .bold))
                }
                .buttonStyle(.borderless)
                .disabled(terminalInput.isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: 780)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(.white.opacity(0.22), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.24), radius: 16, y: 8)
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    private var fireTVRemote: some View {
        VStack(spacing: 12) {
            Text("Fire TV Remote")
                .font(.headline)

            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    remoteButton("arrow.uturn.backward", key: 4)
                    remoteButton("chevron.up", key: 19)
                    remoteButton("house", key: 3)
                }
                GridRow {
                    remoteButton("chevron.left", key: 21)
                    remoteButton("circle.fill", key: 23)
                    remoteButton("chevron.right", key: 22)
                }
                GridRow {
                    remoteButton("line.3.horizontal", key: 82)
                    remoteButton("chevron.down", key: 20)
                    remoteButton("playpause.fill", key: 85)
                }
            }

            HStack(spacing: 12) {
                remoteButton("speaker.minus", key: 25)
                remoteButton("speaker.plus", key: 24)
                remoteButton("microphone", key: 231)
            }
        }
        .frame(width: 220)
    }

    private func remoteButton(_ symbol: String, key: Int) -> some View {
        Button {
            adb.sendKey(key)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 52, height: 52)
        }
        .buttonStyle(.bordered)
        .clipShape(Circle())
    }

    private func submitTerminalInput() {
        let command = terminalInput
        terminalInput = ""
        guard !command.isEmpty else { return }

        if adb.isRootRunning || adb.isShellRunning {
            adb.sendTerminalInput(command)
        } else {
            adb.openShell()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                adb.sendTerminalInput(command)
            }
        }
    }
}

struct TerminalInputField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let onSubmit: () -> Void

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: TerminalInputField

        init(_ parent: TerminalInputField) {
            self.parent = parent
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        @objc func submit(_ sender: NSTextField) {
            parent.text = sender.stringValue
            if !sender.stringValue.isEmpty {
                parent.onSubmit()
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(frame: .zero)
        field.placeholderString = placeholder
        field.isEditable = true
        field.isSelectable = true
        field.isEnabled = true
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .medium)
        field.textColor = .labelColor
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.submit(_:))

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if let window = field.window {
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
                window.makeFirstResponder(field)
            }
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != text {
            field.stringValue = text
        }
    }
}
