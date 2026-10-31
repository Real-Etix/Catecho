import Foundation

/// Paper admission follows the latest completed face, never the target face.
/// Invalidating for a drag, setup or Reduce Motion also rejects old callbacks.
struct ReaderRadioFaceState {
    private var generation: UInt64 = 0
    private(set) var frontReady = false

    mutating func beginTransition() -> UInt64 {
        generation &+= 1
        frontReady = false
        return generation
    }
    @discardableResult mutating func complete(token: UInt64, front: Bool) -> Bool {
        guard token == generation else { return false }
        frontReady = front
        return true
    }
    mutating func invalidate(front: Bool = false) {
        generation &+= 1
        frontReady = front
    }
}
