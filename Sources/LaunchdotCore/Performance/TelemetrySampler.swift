import Darwin
import Foundation

public enum TelemetrySampler {
    public static func sample() -> TelemetrySnapshot {
        let power = powerInfo()
        return TelemetrySnapshot(
            footprintBytes: footprintBytes(),
            cpuMicroseconds: cpuMicroseconds(),
            interruptWakeups: power.cpu_energy.task_interrupt_wakeups,
            platformIdleWakeups: power.cpu_energy.task_platform_idle_wakeups,
            intervals: Signposts.snapshot()
        )
    }

    private static func footprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { raw in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), raw, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }

    private static func powerInfo() -> task_power_info_v2_data_t {
        var info = task_power_info_v2_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_power_info_v2_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { raw in
                task_info(mach_task_self_, task_flavor_t(TASK_POWER_INFO_V2), raw, &count)
            }
        }
        return info
    }

    private static func cpuMicroseconds() -> UInt64 {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return 0 }
        return microseconds(usage.ru_utime) + microseconds(usage.ru_stime)
    }

    private static func microseconds(_ value: timeval) -> UInt64 {
        UInt64(value.tv_sec) * 1_000_000 + UInt64(value.tv_usec)
    }
}
