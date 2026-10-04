//────────────────────────────────────────────────────────────────────────────────────────────────//
//  ┌────────────────┐
//  │   11  12  1    │  This source file is part of the Belville Project.
//  │  10    |    2  │  Copyright 2025- the Belville authors.
//  │  9     @ -- 3  │
//  │   8        4   │  Licensed under Apache License v2.0.
//  │    7  6  5     │
//  └────────────────┘
// SPDX-License-Identifier: Apache-2.0
//────────────────────────────────────────────────────────────────────────────────────────────────//

import Crypto
import NIOCore

public enum ReferenceId {

    /// Convert an IP version 4 or 6 address to reference ID.
    ///
    /// IPv6 addresses are represented as a truncated MD5 of the address, and UNIX domain sockets
    /// although supported by `SocketAddress` are not supported in NTP.
    ///
    /// - Parameter address: The address
    /// - Returns: Reference ID, or `nil` for addresses that aren't IP
    public static func from(_ address: SocketAddress) -> UInt32? {
        switch address {
        case .v4(let v4Address):
            return UInt32(bigEndian: v4Address.address.sin_addr.s_addr)
        case .v6(let v6Address):
            let bytes = withUnsafeBytes(of: v6Address.address.sin6_addr) { unsafe Array($0) }
            return Insecure.MD5.hash(data: bytes).prefix(4).reduce(0) { $0 << 8 | UInt32($1) }
        case .unixDomainSocket:
            return nil
        }
    }

    /// Encode a string-based reference ID to wire format
    /// - Parameter code: Reference ID (e.g. "GPS", "AUTH")
    /// - Returns: `nil` if string is invalid, i.e. too long, empty, or invalid ASCII characters
    public static func encode(_ code: String) -> UInt32? {
        let bytes = Array(code.utf8)
        guard (1...4).contains(bytes.count), bytes.allSatisfy(isVisible) else { return nil }
        return (bytes + [0, 0, 0, 0]).prefix(4).reduce(0) { $0 << 8 | UInt32($1) }
    }

    /// Convert a reference ID into a string, based on the context (stratum).
    ///
    /// This is intended for user-facing output like UI or logging, not for re-use in networking.
    ///
    /// - Note: Because IPv6 addresses are a truncated MD5 of the address, we can't distinguish
    ///         between them and an IPv4 address.
    /// - Parameters:
    ///   - refid: The wire-format of reference ID
    ///   - stratum: Stratum
    /// - Returns: String representation matching, or hex if we're unsure.
    public static func describe(_ refid: UInt32, stratum: UInt8) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: refid >> $0) }
        switch stratum {

        case 0, 1:  // Kiss code for stratum 0, or non-NTP reference for stratum 1
            var code = bytes[...]
            while code.last == 0 { code = code.dropLast() }
            if !code.isEmpty, code.allSatisfy(isVisible) {
                return String(decoding: code, as: UTF8.self)
            }

        case 2...15:  // An IP address or truncated MD5 of an IPv6 address
            // Why do we just shrug our shoulders here and represent everything as an IPv4 address?
            // The answer is "we can't tell". With only 32 bits, due to pigeonholing there is a
            // sufficient number of IPv6 addresses whose truncated MD5 value matches a given IPv4
            // address/reference ID. For example, 2001:db8::1:825b:311b calculates to 0xc000_0201,
            // the same value as 192.0.2.1. Finding more of these is trivial - I found that example
            // in less than 15 minutes of wall time across three CPU cores of a Raspberry Pi 5.
            return bytes.map { String($0) }.joined(separator: ".")

        default:  // Stratum 16+ is unsynchronised, values are unclear
            break
        }
        let hex = String(refid, radix: 16)
        return "0x" + String(repeating: "0", count: 8 - hex.count) + hex
    }

    private static func isVisible(_ byte: UInt8) -> Bool { (0x21...0x7e).contains(byte) }
}
