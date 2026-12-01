import AppKit
import GameController

enum Command { case left, right, up, down, accept, back, previous, next }

struct PadState: Equatable {
    var buttons: Set<String> = []
    var lx: Float = 0, ly: Float = 0, rx: Float = 0, ry: Float = 0, lt: Float = 0, rt: Float = 0
    var dx: Float = 0, dy: Float = 0
    init(_ pad: GCExtendedGamepad? = nil) {
        guard let p = pad else { return }
        let bindings: [(String, GCControllerButtonInput?)] = [
            ("×", p.buttonA), ("○", p.buttonB), ("□", p.buttonX), ("△", p.buttonY),
            ("L1", p.leftShoulder), ("R1", p.rightShoulder), ("L2", p.leftTrigger), ("R2", p.rightTrigger),
            ("L3", p.leftThumbstickButton), ("R3", p.rightThumbstickButton), ("Start", p.buttonMenu), ("Select", p.buttonOptions),
            ("↑", p.dpad.up), ("↓", p.dpad.down), ("←", p.dpad.left), ("→", p.dpad.right)]
        buttons = Set(bindings.compactMap { $0.1?.isPressed == true ? $0.0 : nil })
        lx = p.leftThumbstick.xAxis.value; ly = p.leftThumbstick.yAxis.value
        rx = p.rightThumbstick.xAxis.value; ry = p.rightThumbstick.yAxis.value
        lt = p.leftTrigger.value; rt = p.rightTrigger.value
        dx = p.dpad.xAxis.value; dy = p.dpad.yAxis.value
    }
    var navigation: [Command] {
        var result: [Command] = []
        if min(dx, lx) < -0.55 { result.append(.left) }
        if max(dx, lx) > 0.55 { result.append(.right) }
        if min(dy, ly) < -0.55 { result.append(.down) }
        if max(dy, ly) > 0.55 { result.append(.up) }
        for (key, cmd): (String, Command) in [("×", .accept), ("○", .back), ("L1", .previous), ("R1", .next)] where buttons.contains(key) {
            result.append(cmd)
        }
        return result
    }
}

@MainActor
final class Pads: ObservableObject {
    @Published private(set) var devices: [GCController] = []
    @Published private(set) var state = PadState()
    @Published private(set) var testing = false
    @Published private(set) var current = 0
    var send: ((Command) -> Void)?
    private var held: [ObjectIdentifier: [Command]] = [:]
    private var waitingForRelease: Set<ObjectIdentifier> = []
    private var observers: [NSObjectProtocol] = []
    func name(in language: InterfaceLanguage) -> String { devices.indices.contains(current) ? devices[current].vendorName ?? language.text("Геймпад") : language.text("Нет подключения") }

    init() {
        GCController.shouldMonitorBackgroundEvents = false
        for note in [NSNotification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            observers.append(NotificationCenter.default.addObserver(forName: note, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        }
        refresh()
    }
    func refresh(_ connected: [GCController] = GCController.controllers()) {
        let old = devices.indices.contains(current) ? devices[current] : nil
        devices = connected.filter { $0.extendedGamepad != nil }
        current = devices.firstIndex(where: { $0 === old }) ?? 0
        let connectedIDs = Set(devices.map(ObjectIdentifier.init))
        held = held.filter { connectedIDs.contains($0.key) }
        waitingForRelease.formIntersection(connectedIDs)
        if testing, !devices.contains(where: { $0 === old }) { endTest() }
        for device in devices {
            device.handlerQueue = .main
            device.extendedGamepad?.valueChangedHandler = { [weak self, weak device] p, _ in
                let snapshot = PadState(p)
                MainActor.assumeIsolated {
                    guard let self, let device, let command = self.route(snapshot, from: device),
                          NSApp.isActive, NSApp.modalWindow == nil, NSApp.keyWindow?.attachedSheet == nil else { return }
                    self.send?(command)
                }
            }
        }
    }
    func beginTest() {
        guard devices.indices.contains(current) else { return }
        state = PadState(devices[current].extendedGamepad)
        testing = true
    }

    func endTest() {
        guard testing else { return }
        waitingForRelease.formUnion(held.compactMap { $0.value.isEmpty ? nil : $0.key })
        testing = false
        state = PadState()
    }

    func route(_ value: PadState, from device: GCController) -> Command? {
        let key = ObjectIdentifier(device)
        guard devices.contains(where: { $0 === device }) else { return nil }
        let active = value.navigation
        let fresh = active.filter { !(held[key] ?? []).contains($0) }
        held[key] = active
        if testing {
            if devices[current] === device, state != value { state = value }
            return nil
        }
        if waitingForRelease.contains(key) {
            if active.isEmpty { waitingForRelease.remove(key) }
            return nil
        }
        return fresh.last
    }
    func cycle() {
        guard !testing, !devices.isEmpty else { return }
        current = (current + 1) % devices.count
    }
    func bluetooth() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") { NSWorkspace.shared.open(url) }
    }
}
