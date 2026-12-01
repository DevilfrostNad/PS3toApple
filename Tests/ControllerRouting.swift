// Build with Controllers.swift, then run the resulting executable.
import GameController

@main
struct ControllerRoutingCheck {
    @MainActor static func main() {
        let first = GCController.withExtendedGamepad()
        let other = GCController.withExtendedGamepad()
        let pad = first.extendedGamepad!
        let pads = Pads()
        pads.refresh([first, other])

        func input() -> Command? { pads.route(PadState(pad), from: first) }
        pad.buttonA.setValue(1)
        precondition(input() == .accept)
        pads.beginTest()
        pad.buttonA.setValue(0)
        _ = input()
        for button in [pad.buttonA, pad.buttonB, pad.buttonX, pad.buttonY, pad.buttonMenu,
                       pad.leftShoulder, pad.rightShoulder, pad.leftTrigger, pad.rightTrigger] {
            button.setValue(1)
            precondition(input() == nil && pads.testing && !pads.state.buttons.isEmpty)
            button.setValue(0)
            precondition(input() == nil && pads.state.buttons.isEmpty)
        }
        pad.leftThumbstick.setValueForXAxis(1, yAxis: -1)
        pad.rightThumbstick.setValueForXAxis(-1, yAxis: 1)
        pad.dpad.setValueForXAxis(-1, yAxis: 1)
        precondition(input() == nil && pads.state.lx > 0.9 && pads.state.ry > 0.9)
        precondition(pads.state.buttons.isSuperset(of: ["←", "↑"]))
        let diagnostic = pads.state
        var otherState = PadState()
        otherState.buttons = ["R1"]
        precondition(pads.route(otherState, from: other) == nil && pads.state == diagnostic)

        pads.endTest()
        pad.buttonB.setValue(1)
        precondition(input() == nil)
        pad.leftThumbstick.setValueForXAxis(0, yAxis: 0)
        pad.dpad.setValueForXAxis(0, yAxis: 0)
        pad.buttonB.setValue(0)
        precondition(input() == nil)
        pad.buttonB.setValue(1)
        precondition(input() == .back)
        precondition(input() == nil)
        precondition(pads.route(otherState, from: other) == nil)
        precondition(pads.route(PadState(), from: other) == nil)
        precondition(pads.route(otherState, from: other) == .next)

        pads.beginTest()
        pads.refresh([other])
        precondition(!pads.testing)
        precondition(input() == nil)
        pads.refresh([])
        pads.beginTest()
        precondition(!pads.testing)
        print("PASS: live indicators, no menu commands during test, Options, two controllers, release before navigation, disconnect.")
    }
}
