import Foundation

public final class MemorySampler {
    private let host = mach_host_self()
    private let total: UInt64
    private let pageSize: UInt64

    public init() {
        total = UInt64(Sysctl.int("hw.memsize") ?? 0)
        pageSize = UInt64(vm_kernel_page_size)
    }

    public func sample() -> MemoryStats? {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }

        let c = MemoryStats.compute(
            pageSize: pageSize, total: total,
            internalPages: UInt64(vm.internal_page_count),
            purgeablePages: UInt64(vm.purgeable_count),
            wiredPages: UInt64(vm.wire_count),
            compressedPages: UInt64(vm.compressor_page_count),
            externalPages: UInt64(vm.external_page_count)
        )

        var swap = xsw_usage()
        _ = Sysctl.get("vm.swapusage", &swap)

        var level: Int32 = 1
        _ = Sysctl.get("kern.memorystatus_vm_pressure_level", &level)

        return MemoryStats(
            total: total, used: c.used, app: c.app, wired: c.wired,
            compressed: c.compressed, cached: c.cached, free: c.free,
            swapUsed: swap.xsu_used, swapTotal: swap.xsu_total,
            pressure: MemoryPressure(rawValue: Int(level)) ?? .normal
        )
    }
}
