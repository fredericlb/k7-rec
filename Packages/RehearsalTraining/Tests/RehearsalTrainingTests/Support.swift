import RehearsalTraining

/// A seeded draw, so a test deals the same hand every time.
func seeded(_ seed: UInt64 = 7) -> Rng {
    final class Box: @unchecked Sendable { var state: UInt64; init(_ s: UInt64) { state = s } }
    let box = Box(seed)
    return {
        box.state = box.state &* 6364136223846793005 &+ 1442695040888963407
        return Double(box.state >> 11) / Double(1 << 53)
    }
}
