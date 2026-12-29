import SwiftUI
import CoreMotion

struct RGB {
    let r, g, b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    private init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    func mixed(_ other: RGB, _ t: Double) -> RGB {
        RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    var color: Color { Color(red: r, green: g, blue: b) }
}

/// Náklon telefonu. Běží, jen když je na obrazovce kotouč.
final class MotionSource {
    static let shared = MotionSource()
    private let manager = CMMotionManager()
    private var users = 0

    var gravity: (x: Double, z: Double)? {
        guard let g = manager.deviceMotion?.gravity else { return nil }
        return (x: g.x, z: g.z)
    }

    func start() {
        users += 1
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1 / 60
        manager.startDeviceMotionUpdates()
    }

    func stop() {
        users = max(0, users - 1)
        if users == 0 { manager.stopDeviceMotionUpdates() }
    }
}
