#if os(Linux)
import Glibc
// TODO: Musl?
#elseif os(macOS)
import Darwin
#else
#error("Unsupported platform!")
#endif

/// Provide interfacing between lower level operating system clock and time types
///
/// NTP specific logic is not defined or used here.
public enum Clock {

    /// `clock_id` type
    public typealias ClockId = clockid_t

    public typealias Time = time_t

    public typealias TimeSpec = timespec
}

extension Clock {
    func sys_clock_gettime(_ id: Clock.ClockId, _ tp: UnsafeMutablePointer<TimeSpec>) -> CInt {
        clock_gettime(id, tp)
    }
}
