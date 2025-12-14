import Testing

@testable import Clock

/// # Warning!
///
/// This test assumes that the system clock is configured and _roughly_ accurate to recent wall time.
/// Environments where the clock is very out of date, reset, or unavailable will fail here. We test like this to confirm
/// access to the lower level APIs works, which is depended on by higher-level code.
@Test func get_timeIsAvailable() {
    var timespec = Clock.TimeSpec()
    let _ = Clock.sys_clock_gettime(Clock.realtime, &timespec)
    #expect(timespec.tv_sec > 1_277_078_400)  // Date of NTPv4 (RFC 5905) publication.
}
