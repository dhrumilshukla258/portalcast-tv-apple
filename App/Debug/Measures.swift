#if DEBUG
@preconcurrency import Darwin
import Foundation

/// What a start and an open page cost, for the tests that print it. Not part of a release build.
@MainActor
enum Measures {
    /// Opens without the intro and tells how long Home took: the tests read it from the Filters button.
    static let launchArgument = "-measure-start"
    static var isMeasuring: Bool { ProcessInfo.processInfo.arguments.contains(launchArgument) }

    private static var hasShownHome = false

    /// Home has its first rows. `tell` gets "812 ms, 95.1 MB" once the pictures are in too.
    static func homeIsShown(tell: @escaping @MainActor (String) -> Void) {
        guard isMeasuring, !hasShownHome else { return }
        hasShownHome = true
        // After this turn, in which the rows are laid out and handed to the screen.
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let took = Int((sinceStart * 1000).rounded())
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    tell("\(took) ms, \(megabytes) MB")
                }
            }
        }
    }

    /// Seconds since the system started this process: before anything of the app ran.
    private static var sinceStart: TimeInterval {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, UInt32(name.count), &info, &size, nil, 0) == 0 else { return 0 }
        let start = info.kp_proc.p_starttime
        return Date().timeIntervalSince1970 - Double(start.tv_sec) - Double(start.tv_usec) / 1_000_000
    }

    /// The memory tvOS counts against the app.
    static var megabytes: Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? (Double(info.phys_footprint) / 1_048_576 * 10).rounded() / 10 : 0
    }
}
#endif
