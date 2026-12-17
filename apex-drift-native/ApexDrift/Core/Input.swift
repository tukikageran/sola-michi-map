import Foundation
import GameController

/// Merges on-screen touch buttons, a hardware keyboard and game controllers into one `Controls`.
@MainActor final class InputState {
    var touchLeft = false
    var touchRight = false
    var touchBrake = false
    var touchDrift = false

    func read(autoAccel: Bool) -> Controls {
        var left = touchLeft, right = touchRight, up = false, down = touchBrake, drift = touchDrift

        if let kb = GCKeyboard.coalesced?.keyboardInput {
            func p(_ k: GCKeyCode) -> Bool { kb.button(forKeyCode: k)?.isPressed ?? false }
            left = left || p(.leftArrow) || p(.keyA)
            right = right || p(.rightArrow) || p(.keyD)
            up = up || p(.upArrow) || p(.keyW)
            down = down || p(.downArrow) || p(.keyS)
            drift = drift || p(.spacebar) || p(.leftShift) || p(.rightShift) || p(.keyZ)
        }
        for pad in GCController.controllers() {
            guard let g = pad.extendedGamepad else { continue }
            let x = g.leftThumbstick.xAxis.value
            left = left || x < -0.3 || g.dpad.left.isPressed
            right = right || x > 0.3 || g.dpad.right.isPressed
            up = up || g.rightTrigger.isPressed || g.buttonA.isPressed
            down = down || g.leftTrigger.isPressed || g.buttonX.isPressed
            drift = drift || g.rightShoulder.isPressed || g.leftShoulder.isPressed || g.buttonB.isPressed
        }
        var c = Controls()
        c.steer = (right ? 1 : 0) - (left ? 1 : 0)
        c.brake = down
        c.accel = (autoAccel || up) && !down
        c.drift = drift
        return c
    }
}
