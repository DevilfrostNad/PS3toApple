import AppKit
import GameController

// A display for the guest's TTY output. The guest owns the puzzles, the
// answers and the save file. Only input bytes cross back into the guest.
final class TextGameWindow: NSObject, NSWindowDelegate {
    private let title: String, screen: URL, input: FileHandle, child: Process
    private var window: NSWindow!
    private let heading = NSTextField(labelWithString: "")
    private let bodyText = NSTextField(wrappingLabelWithString: "")
    private let actions = NSStackView()
    private var lastText = ""
    private var monitor: Any?
    private var closing = false

    init(title: String, screen: URL, input: FileHandle, child: Process) {
        self.title = title; self.screen = screen; self.input = input; self.child = child
    }
    func play() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 640,height: 380),
                          styleMask: [.titled,.closable,.miniaturizable], backing: .buffered, defer: false)
        window.title = title
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0.045, green: 0.09, blue: 0.14, alpha: 1)
        heading.font = .monospacedSystemFont(ofSize: 17, weight: .semibold)
        heading.textColor = .systemTeal
        bodyText.font = .systemFont(ofSize: 20)
        bodyText.maximumNumberOfLines = 7
        let hint = NSTextField(labelWithString: "Выбор: 1 / 2 на клавиатуре или × / ○ на геймпаде")
        hint.font = .systemFont(ofSize: 12); hint.textColor = .secondaryLabelColor
        actions.orientation = .horizontal
        actions.spacing = 12
        let box = NSStackView(views: [heading,bodyText,actions,hint])
        box.orientation = .vertical; box.alignment = .leading; box.spacing = 25
        box.translatesAutoresizingMaskIntoConstraints = false
        let content = window.contentView!
        content.addSubview(box)
        NSLayoutConstraint.activate([box.leadingAnchor.constraint(equalTo: content.leadingAnchor,constant: 32),
            box.trailingAnchor.constraint(equalTo: content.trailingAnchor,constant: -32),
            box.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            bodyText.widthAnchor.constraint(equalTo: box.widthAnchor)])
        func bind(_ device: GCController) {
            device.handlerQueue = .main
            for (index, button) in [device.extendedGamepad?.buttonA, device.extendedGamepad?.buttonB].enumerated() {
                button?.pressedChangedHandler = { [weak self] _, _, pressed in
                    if pressed && NSApp.isActive { self?.send(String(index + 1)) }
                }
            }
        }
        GCController.controllers().forEach(bind)
        let connected = NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { note in
            if let device = note.object as? GCController { bind(device) }
        }
        defer { NotificationCenter.default.removeObserver(connected) }
        let menu = NSMenu(), appItem = NSMenuItem(), appMenu = NSMenu(title: title)
        menu.addItem(appItem); appItem.submenu = appMenu
        for (name, shortcut) in [("Закрыть окно", "w"), ("Завершить игру", "q")] {
            let item = appMenu.addItem(withTitle: name, action: #selector(closeWindow), keyEquivalent: shortcut)
            item.target = self
        }
        app.mainMenu = menu
        window.center(); window.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard e.modifierFlags.intersection([.command,.control,.option]).isEmpty,
                  let text=e.charactersIgnoringModifiers, ["1","2"].contains(text) else { return e }
            if !e.isARepeat { self?.send(text) }; return nil
        }
        let timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in self?.refresh() }
        app.run()
        timer.invalidate()
        if let monitor { NSEvent.removeMonitor(monitor) }
        try? input.close()
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !closing { closing = true; send("q"); try? input.close() }
        return true
    }
    @objc private func closeWindow() { window.performClose(nil) }
    @objc private func choose(_ button: NSButton) { send(String(button.tag)) }
    private func send(_ text: String) {
        guard child.isRunning else { return }
        try? input.write(contentsOf: Data(text.utf8))
    }
    private func refresh() {
        guard child.isRunning else {
            NSApp.stop(nil)
            NSApp.postEvent(NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)!, atStart: false)
            return
        }
        guard let handle = try? FileHandle(forReadingFrom: screen) else { return }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd() else { return }
        try? handle.seek(toOffset: end > 32768 ? end - 32768 : 0)
        guard let bytes = try? handle.readToEnd(),
              let text = String(decoding: bytes, as: UTF8.self).components(separatedBy: "\u{c}").last,
              text != lastText else { return }
        lastText = text
        var lines = text.components(separatedBy: "\n")
        heading.stringValue = lines.removeFirst()
        actions.arrangedSubviews.forEach { actions.removeArrangedSubview($0); $0.removeFromSuperview() }
        if let second = lines.indices.first(where: { $0 > 0 && lines[$0].hasPrefix("2   ") && lines[$0-1].hasPrefix("1   ") }) {
            for index in (second-1)...second {
                let button = NSButton(title: lines[index], target: self, action: #selector(choose(_:)))
                button.tag = index == second ? 2 : 1
                button.bezelStyle = .rounded
                actions.addArrangedSubview(button)
            }
            lines.removeSubrange((second-1)...second)
        }
        bodyText.stringValue = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
