import Clock

/// Timestamp64 is an NTP type used for timestamps, specifically for the transmit and receive values,
/// which are used for the base of all time aquisition and ongoing synchronisation.
///
/// NTP era information isn't carried within this data structure as it's always handled separately.
///
/// ## Epochs
///
/// Several epochs are important for us when performing calculations between various timescales:
///
/// |        Date       |    Offset     |   Epoch   |
/// |-------------------|---------------|-----------|
/// | January 1st, 1900 |             0 | NTP Era 0 |
/// | January 1st, 1970 | 2,208,988,800 | UNIX      |
/// | January 1st, 1972 | 2,272,060,800 | UTC       |
///
/// NTP uses a fractional value (1/2^32) to represent sub-second values, and an unsigned 32bit integer
/// for whole seconds. When we convert between fractional second and integer based nanoseconds, there
/// is a tiny amount of precision loss that occurs in the conversion.
public typealias Timestamp64 = UInt64

extension Timestamp64 {

    /// The number of seconds between NTP epoch and UNIX epoch
    ///
    /// We calculate this by multiplying the number of seconds per day (86400)
    /// with the number of days per year by the number of years, and adding the
    /// number of years that are a leap year (17) as additional days, noting
    /// the year 1900 was **not** a leap year.
    static let NTPUnixOffset: UInt64 = (70 * 365 + 17) * 86400

    /// Convert an NTP timestamp representing UTC to POSIX.
    ///
    /// - Returns: A TimeSpec struct
    public func fromNTPUTCtoTimeSpec() -> Clock.TimeSpec {
        let seconds = (self >> 32) - Timestamp64.NTPUnixOffset
        let nseconds = (self & 0xffff_ffff) * 1_000_000_000 / UInt64(UInt32.max)
        return Clock.TimeSpec(
            tv_sec: Int(seconds),
            tv_nsec: Int(nseconds)
        )
    }

    /// Convert a TimeSpec into an Timestamp64
    ///
    /// - Parameters:
    ///     - timespec: A TimeSpec representing system time
    /// - Returns: A Timestamp64 value
    /// - Note: This conversion will result in fractional loss, thus values when cross-checked may vary.
    public static func fromTimeSpecToTimestamp64(_ timespec: Clock.TimeSpec) -> Timestamp64 {
        let seconds = UInt64(timespec.tv_sec) + Timestamp64.NTPUnixOffset
        let fraction_sec = (UInt64(timespec.tv_nsec) << 32) / 1_000_000_000
        return seconds << 32 | fraction_sec
    }

}
