/// How fast the GPU ran since the last sample. A dozen clock speeds say little, so they are put into three groups.
struct GPUPace {
    typealias Clock = (ghz: Double, share: Double)
    /// The clock speeds of each group, slowest first. They cover equal parts of the range; a group may be empty.
    let slow: [Clock], medium: [Clock], fast: [Clock]

    /// `clocks` are in order, slowest first.
    init(_ clocks: [Clock]) {
        let bottom = clocks.first?.ghz ?? 0, third = ((clocks.last?.ghz ?? 0) - bottom) / 3
        // A GPU with a single clock speed is never slow.
        slow = clocks.filter { third > 0 && $0.ghz < bottom + third }
        medium = clocks.filter { $0.ghz >= bottom + third && $0.ghz < bottom + 2 * third }
        fast = clocks.filter { $0.ghz >= bottom + 2 * third }
    }
    /// The share of time that the GPU spent in a group.
    static func share(_ group: [Clock]) -> Double { min(1, group.reduce(0) { $0 + $1.share }) }
}
