import Foundation

/// The resident memory of this process, as the system accounts it.
enum ProcessMemory {
    /// The physical footprint of the process, in bytes: anonymous and compressed memory plus
    /// what the system charges to it, which is the figure memory pressure and termination
    /// decisions are based on. File-backed pages that are merely mapped are not counted, so a
    /// model whose weights are read from its file costs nothing here until they are expanded.
    ///
    /// - Returns: 0 when the kernel does not answer, never a negative value.
    static func physicalFootprint() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
    }
}
