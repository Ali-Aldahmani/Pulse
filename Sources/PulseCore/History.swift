import Foundation

/// Fixed-size buffer; appending never allocates.
public struct RingBuffer: Sendable, Equatable {
    public let capacity: Int
    private var storage: [Double]
    private var head = 0
    public private(set) var count = 0

    public init(capacity: Int) {
        precondition(capacity > 0)
        self.capacity = capacity
        storage = Array(repeating: 0, count: capacity)
    }

    public mutating func append(_ value: Double) {
        storage[head] = value
        head = (head + 1) % capacity
        count = Swift.min(count + 1, capacity)
    }

    public var last: Double? {
        count == 0 ? nil : storage[(head - 1 + capacity) % capacity]
    }

    /// Oldest first, at most `n` most recent values.
    public func suffix(_ n: Int) -> [Double] {
        let k = Swift.min(n, count)
        var out = [Double]()
        out.reserveCapacity(k)
        let start = (head - k + capacity) % capacity
        for i in 0..<k { out.append(storage[(start + i) % capacity]) }
        return out
    }

    public var values: [Double] { suffix(count) }

    public var max: Double? { count == 0 ? nil : suffix(count).max() }
}

/// In-memory history, 10 minutes at 1 s. Nothing is written to disk.
public struct History: Sendable {
    public static let capacity = 600

    public var cpu = RingBuffer(capacity: capacity)
    public var memory = RingBuffer(capacity: capacity)
    public var swap = RingBuffer(capacity: capacity)
    public var gpu = RingBuffer(capacity: capacity)
    public var cpuTemp = RingBuffer(capacity: capacity)
    public var gpuTemp = RingBuffer(capacity: capacity)
    public var power = RingBuffer(capacity: capacity)
    public var fan = RingBuffer(capacity: capacity)
    public var battery = RingBuffer(capacity: capacity)
    public var netIn = RingBuffer(capacity: capacity)
    public var netOut = RingBuffer(capacity: capacity)
    public var diskRead = RingBuffer(capacity: capacity)
    public var diskWrite = RingBuffer(capacity: capacity)

    public init() {}

    public mutating func append(_ s: Snapshot) {
        if let c = s.cpu { cpu.append(c.total) }
        if let m = s.memory {
            memory.append(m.usedPercent)
            swap.append(Double(m.swapUsed))
        }
        if let g = s.gpu { gpu.append(g.utilization) }
        if let t = s.temps {
            if let c = t.cpu { cpuTemp.append(c) }
            if let g = t.gpu { gpuTemp.append(g) }
        }
        if let p = s.power, let w = p.system ?? p.package { power.append(w) }
        if let f = s.fans, let first = f.fans.first { fan.append(first.rpm) }
        if let b = s.battery { battery.append(b.percent) }
        if let n = s.network {
            netIn.append(n.inRate)
            netOut.append(n.outRate)
        }
        if let d = s.disk {
            diskRead.append(d.readRate)
            diskWrite.append(d.writeRate)
        }
    }
}
