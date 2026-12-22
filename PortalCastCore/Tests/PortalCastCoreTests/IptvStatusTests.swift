import XCTest
@testable import PortalCastCore

final class IptvStatusTests: XCTestCase {
    private final class Clock: @unchecked Sendable { var now = Sample.start }

    func testOnlyAChangeIsTold() {
        let clock = Clock()
        let status = IptvStatus(now: { clock.now })
        XCTAssertTrue(status.isQuiet, "nothing heard yet")
        XCTAssertFalse(status.report("online"))
        XCTAssertTrue(status.report("OFFLINE"))
        XCTAssertFalse(status.report("offline"))
        XCTAssertTrue(status.isOffline)
        clock.now += 299
        XCTAssertFalse(status.isQuiet)
        clock.now += 1
        XCTAssertTrue(status.isQuiet)
        XCTAssertTrue(status.report("online"))
        XCTAssertFalse(status.isOffline)
    }
}
