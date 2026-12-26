import Foundation
import Darwin

@MainActor
final class ADBService: ObservableObject {
    @Published var devices: [ADBDevice] = []
    @Published var selectedSerial: String = ""
    @Published var output: [String] = []
    @Published var isBusy = false
    @Published var isRootRunning = false
    @Published var isShellRunning = false
    @Published var isScanning = false

    struct ADBDevice: Identifiable, Hashable {
        let id: String
        let state: String
        let name: String
        let model: String
        let isFireTV: Bool

        var displayName: String {
            if !name.isEmpty { return name }
            if !model.isEmpty { return model }
            return id
        }
    }

    private var rootProcess: Process?
    private var rootInput: FileHandle?
    private var shellProcess: Process?
    private var shellInput: FileHandle?

    func adbPath() -> String? {
        if let resources = Bundle.main.resourceURL {
            let bundled = resources.appendingPathComponent("GhostLock-tv/bin/macos/adb").standardizedFileURL
            if FileManager.default.isExecutableFile(atPath: bundled.path) {
                return bundled.path
            }
        }

        let appSource = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let projectRoot = appSource.deletingLastPathComponent().standardizedFileURL

        let candidates = [
            projectRoot.appendingPathComponent("bin/macos/adb").path,
            projectRoot.appendingPathComponent("dist/ghostlock-tv-v1.0.0/bin/macos/adb").path,
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb",
            "/usr/bin/adb"
        ]
        if let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return found
        }
        return shellLookup("adb")
    }

    func rootScriptPath() -> String? {
        if let resources = Bundle.main.resourceURL {
            let bundled = resources.appendingPathComponent("GhostLock-tv/root.sh").standardizedFileURL
            if FileManager.default.isReadableFile(atPath: bundled.path) {
                return bundled.path
            }
        }

        let appSource = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let candidates = [
            appSource.deletingLastPathComponent().appendingPathComponent("root.sh").standardizedFileURL.path,
            appSource.deletingLastPathComponent().appendingPathComponent("dist/ghostlock-tv-v1.0.0/root.sh").standardizedFileURL.path
        ]
        return candidates.first(where: { FileManager.default.isReadableFile(atPath: $0) })
    }

    private func shellLookup(_ name: String) -> String? {
        guard let path = runExecutable("/usr/bin/which", [name]).output.trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: "\n").first,
              !path.isEmpty else { return nil }
        return path
    }

    func refreshDevices() {
        guard let adb = adbPath() else {
            append("ADB not found. Bundle or install Android Platform Tools.")
            return
        }
        let result = runExecutable(adb, ["devices", "-l"])
        var found: [ADBDevice] = []
        for line in result.output.components(separatedBy: .newlines) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2, fields[0] != "List" else { continue }
            let id = String(fields[0])
            let state = String(fields[1])

            var model = ""
            var manufacturer = ""
            var deviceName = ""
            var characteristics = ""
            if state == "device" {
                model = adbProperty(adb, serial: id, name: "ro.product.model")
                manufacturer = adbProperty(adb, serial: id, name: "ro.product.manufacturer")
                deviceName = adbProperty(adb, serial: id, name: "ro.product.name")
                characteristics = adbProperty(adb, serial: id, name: "ro.build.characteristics")
            }

            let loweredModel = model.lowercased()
            let loweredManufacturer = manufacturer.lowercased()
            let isFireTV = loweredManufacturer == "amazon" ||
                loweredModel.hasPrefix("aft") ||
                characteristics.lowercased().contains("tv")
            let displayName = !model.isEmpty ? model : (!deviceName.isEmpty ? deviceName : id)

            found.append(ADBDevice(id: id, state: state, name: displayName,
                                   model: model, isFireTV: isFireTV))
        }
        devices = found
        if !found.contains(where: { $0.id == selectedSerial }) {
            selectedSerial = found.first?.id ?? ""
        }
    }

    func rootDevice() {
        guard let script = rootScriptPath() else {
            append("No root.sh found in GhostLock-tv or its packaged distribution.")
            return
        }
        guard let serial = serialArgument() else {
            append("No ADB device selected. Select a device in the sidebar.")
            return
        }
        stopRoot()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script, serial]
        if let adb = adbPath() {
            process.environment = ProcessInfo.processInfo.environment
            process.environment?["ADB"] = adb
        }
        process.currentDirectoryURL = URL(fileURLWithPath: (script as NSString).deletingLastPathComponent)
        let input = Pipe()
        process.standardInput = input
        rootInput = input.fileHandleForWriting
        attach(process)
        append("Starting root automation for \(serial)\n")
        do {
            try process.run()
        } catch {
            rootInput = nil
            append("Cannot start root automation: \(error.localizedDescription)")
            return
        }
        rootProcess = process
        isRootRunning = true
    }

    func sideload(url: URL) {
        guard let adb = adbPath(), !selectedSerial.isEmpty else { return }
        isBusy = true
        let file = url.path
        append("Installing \((file as NSString).lastPathComponent)...")
        Task {
            let result = runExecutable(adb, ["-s", selectedSerial, "install", "-r", file])
            append(result.output)
            append(result.error)
            isBusy = false
        }
    }

    func shell(_ command: String) {
        guard let adb = adbPath(), !selectedSerial.isEmpty else { return }
        isBusy = true
        let result = runExecutable(adb, ["-s", selectedSerial, "shell", command])
        append(result.output)
        append(result.error)
        isBusy = false
    }

    func openShell() {
        guard let adb = adbPath(), !selectedSerial.isEmpty else {
            append("Select a connected device first.")
            return
        }
        stopShell()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: adb)
        process.arguments = ["-s", selectedSerial, "shell"]

        let pipe = Pipe()
        let input = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = input
        shellInput = input.fileHandleForWriting

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor [weak self] in
                self?.append(text)
            }
        }

        process.terminationHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.append("\nADB shell exited.")
                self?.shellProcess = nil
                self?.shellInput = nil
                self?.isShellRunning = false
            }
        }

        do {
            try process.run()
            shellProcess = process
            isShellRunning = true
            append("Opening interactive ADB shell: \(selectedSerial)")
        } catch {
            append("Cannot open ADB shell: \(error.localizedDescription)")
        }
    }

    func sendShellInput(_ command: String) {
        let value = command.trimmingCharacters(in: .newlines)
        guard !value.isEmpty else { return }
        guard isShellRunning, let input = shellInput else {
            append("ADB shell is not open.")
            return
        }
        append("$ \(value)")
        if let data = (value + "\n").data(using: .utf8) {
            input.write(data)
        }
    }

    func sendTerminalInput(_ command: String) {
        let value = command.trimmingCharacters(in: .newlines)
        guard !value.isEmpty else { return }
        if isRootRunning, let input = rootInput {
            if let data = (value + "\n").data(using: .utf8) {
                input.write(data)
            }
            append("$ \(value)")
        } else {
            sendShellInput(value)
        }
    }

    func stopShell() {
        try? shellInput?.close()
        shellInput = nil
        shellProcess?.terminate()
        shellProcess = nil
        isShellRunning = false
    }

    func sendKey(_ keyCode: Int) {
        guard let adb = adbPath(), !selectedSerial.isEmpty else { return }
        _ = runExecutable(adb, ["-s", selectedSerial, "shell", "input", "keyevent", String(keyCode)])
    }

    func setDeveloperSettings() {
        let commands = [
            "settings put global adb_enabled 1",
            "settings put global stay_on_while_plugged_in 3",
            "settings put system screen_off_timeout 1800000"
        ]
        for command in commands { shell(command) }
    }

    func stopRoot() {
        try? rootInput?.close()
        rootInput = nil
        rootProcess?.terminate()
        rootProcess = nil
        isRootRunning = false
    }

    func clearOutput() { output.removeAll() }

    private func serialArgument() -> String? {
        selectedSerial.isEmpty ? nil : selectedSerial
    }

    private func attach(_ process: Process) {
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor [weak self] in
                self?.append(text)
            }
        }
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.append("\nRoot process exited.")
                self?.refreshDevices()
                self?.rootProcess = nil
                self?.rootInput = nil
                self?.isRootRunning = false
            }
        }
    }

    private struct CommandResult {
        let output: String
        let error: String
        let status: Int32
    }

    private func runExecutable(_ executable: String, _ arguments: [String]) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do {
            try process.run()
            let outputData = out.fileHandleForReading.readDataToEndOfFile()
            let errorData = err.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return CommandResult(
                output: String(data: outputData, encoding: .utf8) ?? "",
                error: String(data: errorData, encoding: .utf8) ?? "",
                status: process.terminationStatus
            )
        } catch {
            return CommandResult(output: "", error: error.localizedDescription, status: -1)
        }
    }

    private func append(_ text: String) {
        guard !text.isEmpty else { return }
        let chunk = text.trimmingCharacters(in: .newlines)
        guard !chunk.isEmpty else { return }
        output.append(contentsOf: chunk.components(separatedBy: .newlines))
        if output.count > 3000 { output.removeFirst(output.count - 3000) }
    }

    private func adbProperty(_ adb: String, serial: String, name: String) -> String {
        runExecutable(adb, ["-s", serial, "shell", "getprop", name])
            .output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func connect(address: String) {
        guard let adb = adbPath() else { return }
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let target = trimmed.contains(":") ? trimmed : "\(trimmed):5555"
        append("Connecting to \(target)…")
        let result = runExecutable(adb, ["connect", target])
        append(result.output)
        append(result.error)
        refreshDevices()
    }

    func searchNetwork() {
        guard !isScanning, let adb = adbPath() else { return }
        isScanning = true
        append("Searching the local network for ADB devices…")

        Task.detached {
            let found = ADBService.scanLocalSubnet()
            for host in found.sorted() {
                _ = ADBService.runProcessStatus(adb, ["connect", "\(host):5555"])
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isScanning = false
                self.refreshDevices()
                self.append("Network scan complete. Found \(found.count) ADB port(s).")
            }
        }
    }

    nonisolated private static func runProcess(_ executable: String, _ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do {
            try process.run()
            let result = out.fileHandleForReading.readDataToEndOfFile()
            let error = err.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (String(data: result, encoding: .utf8) ?? "") +
                   (String(data: error, encoding: .utf8) ?? "")
        } catch {
            return error.localizedDescription
        }
    }

    nonisolated private static func runProcessStatus(_ executable: String, _ arguments: [String]) -> (output: String, status: Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do {
            try process.run()
            let result = out.fileHandleForReading.readDataToEndOfFile()
            let error = err.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let output = (String(data: result, encoding: .utf8) ?? "") +
                         (String(data: error, encoding: .utf8) ?? "")
            return (output, process.terminationStatus)
        } catch {
            return (error.localizedDescription, -1)
        }
    }

    nonisolated private static func scanLocalSubnet() -> [String] {
        var prefix: String?
        for interface in ["en0", "en1", "bridge100"] {
            let result = runProcess("/usr/sbin/ipconfig", ["getifaddr", interface])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !result.isEmpty {
                let parts = result.split(separator: ".")
                if parts.count == 4 {
                    prefix = parts[0...2].joined(separator: ".")
                    break
                }
            }
        }
        guard let prefix else { return [] }

        var found: [String] = []
        let lock = NSLock()
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "ghostlock.network.scan", attributes: .concurrent)

        for host in 1...254 {
            group.enter()
            queue.async {
                defer { group.leave() }
                let address = "\(prefix).\(host)"
                let probe = runProcessStatus("/usr/bin/nc", ["-z", "-w", "0.12", address, "5555"])
                if probe.status == 0 {
                    lock.lock()
                    found.append(address)
                    lock.unlock()
                }
            }
        }
        group.wait()
        return found
    }
}
