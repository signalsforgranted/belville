#if os(macOS)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#else
#error("Unsupported platform!")
#endif

/// Provide interfacing between lower level operating system clock and time types
///
///
public struct Clock: RawRepresentable {

    public var rawValue: ClockId

    /// `clock_id` type
    ///
    /// This value can vary between operating systems, however POSIX specifies:
    /// * `CLOCK_REALTIME` represents wall time, usually offset from UNIX Epoch
    /// * `CLOCK_MONOTONIC` represents a guaranteed monotonic offset, usually counting from system start
    public typealias ClockId = clockid_t

    /// `timespec` data structure
    ///
    /// This comprises of two values:
    /// * `tv_sec` which is whole seconds from a given epoch based on the ``ClockId``
    /// * `nv_sec` subsequent nano seconds
    public typealias TimeSpec = timespec

    public init(rawValue: ClockId) {
        self.rawValue = rawValue
    }
}

extension Clock {

    /// ``CLOCK_MONOTONIC`` is a monotonic clock which always increments, even when the system is asleep.
    public static var monotonic: ClockId { Clock(rawValue: CLOCK_MONOTONIC).rawValue }

    /// ``CLOCK_REALTIME`` is the system wall time, the same value as `gettimeofday(2)`.
    public static var realtime: ClockId { Clock(rawValue: CLOCK_REALTIME).rawValue }

    ///
    ///
    /// This call matches ``clock_gettime`` in function.
    /// - Parameters:
    ///     - id: The clock ID/type
    ///     - tp: The timespec struct to update.
    /// - Returns: An integer where 0 is success, and a -1 indicates an error.
    public static func sys_clock_gettime(_ id: Clock.ClockId, _ tp: UnsafeMutablePointer<TimeSpec>) -> CInt {
        clock_gettime(id, tp)
    }

}
