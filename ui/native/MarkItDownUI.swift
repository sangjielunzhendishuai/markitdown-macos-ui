import AppKit

// Native macOS front-end for MarkItDown.
//
// The AppKit process owns the UI only. Conversions run in a Python worker.
// In development it uses the repository-local `.venv`; packaged release builds
// use the Python runtime stored in `MarkItDown UI.app/Contents/Resources`.

struct ConvertResponse: Decodable {
    let ok: Bool
    let result: ConvertResult?
    let error: String?
}

struct ConvertResult: Decodable {
    let source_name: String
    let markdown: String
    let bytes: Int
    let characters: Int
    let lines: Int
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private let sourceType = NSSegmentedControl(labels: ["File", "URL", "Path"], trackingMode: .selectOne, target: nil, action: nil)
    private let sourceField = NSTextField()
    private let browseButton = NSButton(title: "Browse", target: nil, action: nil)
    private let extensionField = NSTextField()
    private let mimeField = NSTextField()
    private let charsetField = NSTextField()
    private let keepDataUris = NSButton(checkboxWithTitle: "Keep data URIs", target: nil, action: nil)
    private let usePlugins = NSButton(checkboxWithTitle: "Enable installed plugins", target: nil, action: nil)
    private let convertButton = NSButton(title: "Convert", target: nil, action: nil)
    private let copyButton = NSButton(title: "Copy", target: nil, action: nil)
    private let saveButton = NSButton(title: "Save .md", target: nil, action: nil)
    private let logButton = NSButton(title: "Log", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "Ready")
    private let statsLabel = NSTextField(labelWithString: "0 lines   0 characters   0 bytes")
    private let outputView = NSTextView()
    private var currentSourceName = "converted"
    private let ink = NSColor(calibratedRed: 0.11, green: 0.14, blue: 0.16, alpha: 1)
    private let muted = NSColor(calibratedRed: 0.38, green: 0.43, blue: 0.46, alpha: 1)
    private let inputBackground = NSColor(calibratedWhite: 1.0, alpha: 1)

    private var resourcesRoot: URL? {
        Bundle.main.resourceURL
    }

    private var repoRoot: URL {
        // The app bundle is stored at the repository root. Keep this path logic
        // simple so double-click launches and direct binary launches both work.
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension == "app" {
            return bundleURL.deletingLastPathComponent()
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }

    private var workerPython: URL {
        if let resourcesRoot {
            let packagedPython = resourcesRoot.appendingPathComponent("python/bin/python3.12")
            if FileManager.default.isExecutableFile(atPath: packagedPython.path) {
                return packagedPython
            }
        }
        return repoRoot.appendingPathComponent(".venv/bin/python")
    }

    private var workerScript: URL {
        if let resourcesRoot {
            let packagedWorker = resourcesRoot.appendingPathComponent("ui/convert_worker.py")
            if FileManager.default.fileExists(atPath: packagedWorker.path) {
                return packagedWorker
            }
        }
        return repoRoot.appendingPathComponent("ui/convert_worker.py")
    }

    private var workerDirectory: URL {
        if let resourcesRoot,
           FileManager.default.fileExists(atPath: resourcesRoot.appendingPathComponent("ui/convert_worker.py").path) {
            return resourcesRoot
        }
        return repoRoot
    }

    private var logURL: URL {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        return library.appendingPathComponent("Logs/MarkItDown UI/markitdown-ui.log")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        // Force light Aqua rendering. Without this, dark-mode system controls can
        // render light text on the app's intentionally light custom backgrounds.
        NSApp.appearance = NSAppearance(named: .aqua)
        buildWindow()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    private func buildWindow() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1120, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MarkItDown UI"
        window.appearance = NSAppearance(named: .aqua)
        window.center()
        window.minSize = NSSize(width: 860, height: 560)

        let root = NSStackView()
        root.orientation = .horizontal
        root.spacing = 0
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = root

        let sidebar = NSView()
        sidebar.wantsLayer = true
        sidebar.layer?.backgroundColor = NSColor(calibratedRed: 0.93, green: 0.95, blue: 0.94, alpha: 1).cgColor
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(sidebar)

        let main = NSView()
        main.wantsLayer = true
        main.layer?.backgroundColor = NSColor(calibratedRed: 0.965, green: 0.96, blue: 0.93, alpha: 1).cgColor
        main.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(main)

        NSLayoutConstraint.activate([
            sidebar.widthAnchor.constraint(equalToConstant: 360),
            root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor)
        ])

        buildSidebar(sidebar)
        buildMain(main)
        window.makeKeyAndOrderFront(nil)
    }

    private func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        field.textColor = muted
        return field
    }

    private func configureInput(_ field: NSTextField) {
        field.textColor = ink
        field.backgroundColor = inputBackground
        field.drawsBackground = true
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.font = NSFont.systemFont(ofSize: 13)
    }

    private func buildSidebar(_ parent: NSView) {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(stack)

        let title = NSTextField(labelWithString: "MarkItDown")
        title.font = NSFont.systemFont(ofSize: 24, weight: .bold)
        title.textColor = ink
        let subtitle = NSTextField(labelWithString: "Convert files, URLs, and local paths to Markdown")
        subtitle.font = NSFont.systemFont(ofSize: 13)
        subtitle.textColor = muted

        sourceType.selectedSegment = 0
        sourceType.target = self
        sourceType.action = #selector(sourceTypeChanged)
        sourceType.setWidth(96, forSegment: 0)
        sourceType.setWidth(96, forSegment: 1)
        sourceType.setWidth(96, forSegment: 2)

        sourceField.placeholderString = "Choose a file"
        sourceField.lineBreakMode = .byTruncatingMiddle
        configureInput(sourceField)
        browseButton.target = self
        browseButton.action = #selector(chooseFile)

        let sourceRow = NSStackView(views: [sourceField, browseButton])
        sourceRow.orientation = .horizontal
        sourceRow.spacing = 8
        sourceField.widthAnchor.constraint(equalToConstant: 224).isActive = true

        extensionField.placeholderString = ".pdf"
        mimeField.placeholderString = "application/pdf"
        charsetField.placeholderString = "utf-8"
        for field in [extensionField, mimeField, charsetField] {
            configureInput(field)
            field.widthAnchor.constraint(equalToConstant: 292).isActive = true
        }

        convertButton.bezelStyle = .rounded
        convertButton.keyEquivalent = "\r"
        convertButton.target = self
        convertButton.action = #selector(convert)

        statusLabel.font = NSFont.systemFont(ofSize: 12)
        statusLabel.textColor = muted
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 4
        statusLabel.widthAnchor.constraint(equalToConstant: 292).isActive = true

        for view in [
            title,
            subtitle,
            spacer(6),
            label("Input source"),
            sourceType,
            sourceRow,
            spacer(6),
            label("Extension hint"),
            extensionField,
            label("MIME type"),
            mimeField,
            label("Charset"),
            charsetField,
            keepDataUris,
            usePlugins,
            spacer(6),
            convertButton,
            statusLabel
        ] {
            stack.addArrangedSubview(view)
        }

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: parent.trailingAnchor, constant: -28),
            stack.topAnchor.constraint(equalTo: parent.topAnchor, constant: 28)
        ])
    }

    private func buildMain(_ parent: NSView) {
        let title = NSTextField(labelWithString: "Markdown Output")
        title.font = NSFont.systemFont(ofSize: 22, weight: .bold)
        title.textColor = ink
        title.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(title)

        let actions = NSStackView(views: [copyButton, saveButton])
        actions.orientation = .horizontal
        actions.spacing = 8
        actions.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(actions)
        copyButton.target = self
        copyButton.action = #selector(copyOutput)
        saveButton.target = self
        saveButton.action = #selector(saveOutput)
        logButton.target = self
        logButton.action = #selector(openLog)
        actions.addArrangedSubview(logButton)

        statsLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        statsLabel.textColor = muted
        statsLabel.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(statsLabel)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.borderType = .lineBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        outputView.isEditable = true
        outputView.isRichText = false
        outputView.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        outputView.textColor = ink
        outputView.backgroundColor = inputBackground
        outputView.insertionPointColor = ink
        outputView.string = ""
        outputView.textContainerInset = NSSize(width: 12, height: 12)
        scroll.documentView = outputView
        parent.addSubview(scroll)

        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: 28),
            title.topAnchor.constraint(equalTo: parent.topAnchor, constant: 28),
            actions.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -28),
            actions.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            statsLabel.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            statsLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 16),
            scroll.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: 28),
            scroll.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -28),
            scroll.topAnchor.constraint(equalTo: statsLabel.bottomAnchor, constant: 14),
            scroll.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -28)
        ])
    }

    private func spacer(_ height: CGFloat) -> NSView {
        let view = NSView()
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        return view
    }

    @objc private func sourceTypeChanged() {
        switch sourceType.selectedSegment {
        case 0:
            sourceField.placeholderString = "Choose a file"
            browseButton.isHidden = false
        case 1:
            sourceField.placeholderString = "https://example.com/file.pdf"
            browseButton.isHidden = true
        default:
            sourceField.placeholderString = "/Users/you/document.pdf"
            browseButton.isHidden = true
        }
        sourceField.stringValue = ""
    }

    @objc private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            sourceField.stringValue = url.path
        }
    }

    @objc private func convert() {
        let source = sourceField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if source.isEmpty {
            showError("Choose or enter a source first.")
            return
        }

        convertButton.isEnabled = false
        statusLabel.stringValue = "Converting..."

        let payload: [String: Any] = [
            "source_type": selectedSourceType(),
            "source": source,
            "extension": extensionField.stringValue,
            "mime_type": mimeField.stringValue,
            "charset": charsetField.stringValue,
            "keep_data_uris": keepDataUris.state == .on,
            "use_plugins": usePlugins.state == .on
        ]

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                self.log("Starting conversion for \(source)")
                let result = try self.runWorker(payload: payload)
                DispatchQueue.main.async {
                    self.applyResult(result)
                }
            } catch {
                DispatchQueue.main.async {
                    self.convertButton.isEnabled = true
                    self.statusLabel.stringValue = error.localizedDescription
                    self.log("Conversion failed: \(error.localizedDescription)")
                    self.showError(error.localizedDescription)
                }
            }
        }
    }

    private func selectedSourceType() -> String {
        switch sourceType.selectedSegment {
        case 1: return "url"
        case 2: return "path"
        default: return "file"
        }
    }

    private func runWorker(payload: [String: Any]) throws -> ConvertResult {
        let python = workerPython
        let worker = workerScript
        if !FileManager.default.isExecutableFile(atPath: python.path) {
            throw NSError(domain: "MarkItDownUI", code: 1, userInfo: [NSLocalizedDescriptionKey: "Python runtime not found. Rebuild the app or run setup first."])
        }
        if !FileManager.default.fileExists(atPath: worker.path) {
            throw NSError(domain: "MarkItDownUI", code: 1, userInfo: [NSLocalizedDescriptionKey: "Conversion worker not found."])
        }

        let process = Process()
        process.executableURL = python
        process.arguments = [worker.path]
        process.currentDirectoryURL = workerDirectory

        let input = Pipe()
        let output = Pipe()
        let errorPipe = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errorPipe

        // Send a compact JSON payload to the Python worker. This keeps the Swift
        // UI independent of MarkItDown internals and avoids reimplementing CLI parsing.
        log("Worker python: \(python.path)")
        log("Worker script: \(worker.path)")
        try process.run()
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        input.fileHandleForWriting.write(data)
        input.fileHandleForWriting.closeFile()
        process.waitUntilExit()

        let stdout = output.fileHandleForReading.readDataToEndOfFile()
        let stderr = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let stdoutText = String(data: stdout, encoding: .utf8) ?? ""
        let stderrText = String(data: stderr, encoding: .utf8) ?? ""
        if !stderrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            log("Worker stderr:\n\(stderrText)")
        }
        log("Worker exit code: \(process.terminationStatus)")

        let decoder = JSONDecoder()
        do {
            let response = try decoder.decode(ConvertResponse.self, from: stdout)
            if process.terminationStatus != 0 || !response.ok {
                let message = response.error ?? "Conversion failed."
                log("Worker JSON error: \(message)")
                throw NSError(domain: "MarkItDownUI", code: 2, userInfo: [NSLocalizedDescriptionKey: message])
            }
            if let result = response.result {
                return result
            }
            throw NSError(domain: "MarkItDownUI", code: 4, userInfo: [NSLocalizedDescriptionKey: "Conversion failed."])
        } catch let error as DecodingError {
            let message = stderrText.isEmpty ? stdoutText : stderrText
            log("Worker JSON decode failed: \(error)")
            log("Worker stdout:\n\(stdoutText)")
            throw NSError(domain: "MarkItDownUI", code: 3, userInfo: [NSLocalizedDescriptionKey: message.isEmpty ? error.localizedDescription : message])
        }
    }

    private func applyResult(_ result: ConvertResult) {
        currentSourceName = result.source_name
        outputView.string = result.markdown
        statsLabel.stringValue = "\(result.lines) lines   \(result.characters) characters   \(result.bytes) bytes"
        statusLabel.stringValue = "Converted: \(result.source_name)"
        log("Converted \(result.source_name): \(result.lines) lines, \(result.characters) characters, \(result.bytes) bytes")
        convertButton.isEnabled = true
    }

    @objc private func copyOutput() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(outputView.string, forType: .string)
        statusLabel.stringValue = "Copied Markdown to clipboard."
    }

    @objc private func saveOutput() {
        if outputView.string.isEmpty {
            showError("There is no Markdown to save.")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = []
        panel.nameFieldStringValue = "\(URL(fileURLWithPath: currentSourceName).deletingPathExtension().lastPathComponent).md"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try outputView.string.write(to: url, atomically: true, encoding: .utf8)
                statusLabel.stringValue = "Saved: \(url.path)"
            } catch {
                showError(error.localizedDescription)
            }
        }
    }

    @objc private func openLog() {
        let url = logURL
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: Data(), attributes: nil)
        }
        NSWorkspace.shared.open(url)
    }

    private func log(_ message: String) {
        let formatter = ISO8601DateFormatter()
        let line = "[\(formatter.string(from: Date()))] \(message)\n"
        let directory = logURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: logURL.path) {
                FileManager.default.createFile(atPath: logURL.path, contents: Data(), attributes: nil)
            }
            let handle = try FileHandle(forWritingTo: logURL)
            try handle.seekToEnd()
            if let data = line.data(using: .utf8) {
                try handle.write(contentsOf: data)
            }
            try handle.close()
        } catch {
            NSLog("MarkItDown UI log failed: \(error.localizedDescription)")
        }
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "MarkItDown UI"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
