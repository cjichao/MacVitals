import Darwin

struct ProcessCounters {
    let started: UInt64
    let memory: UInt64
    let cpuTime: UInt64

    static func read(pid: pid_t) -> Self? {
        var usage = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
            }
        }
        guard result == 0 else { return nil }
        return Self(started: usage.ri_proc_start_abstime, memory: usage.ri_phys_footprint,
                    cpuTime: usage.ri_user_time + usage.ri_system_time)
    }
}
