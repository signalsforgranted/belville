import NIOCore
import Testing

@testable import NTS

// Unlike NTP Parser/Encoder tests, real world fixture data is hard to come by,
// given it's always done under the cloak of TLS. So for now we will "dogfood" it
// (aka parser and encoder can just process things). This will assert they are
// either **both** correct or incorrect*, and later integration/interop testing
// can confirm any issues.
//
// * Sometimes this doesn't always happen in edge cases.
@Test func testNTSParse() throws {

}
