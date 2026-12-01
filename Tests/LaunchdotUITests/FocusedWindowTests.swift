import XCTest
import CoreGraphics
@testable import LaunchdotUI

final class FocusedWindowTests: XCTestCase {
    func testPicksTheFrontmostAppsTopMostNormalWindow() {
        let entries = [
            WindowListEntry(ownerPID: 10, layer: 25, bounds: CGRect(x: 0, y: 0, width: 1512, height: 30)),
            WindowListEntry(ownerPID: 20, layer: 0, bounds: CGRect(x: 100, y: 50, width: 400, height: 300)),
            WindowListEntry(ownerPID: 10, layer: 0, bounds: CGRect(x: 900, y: 80, width: 600, height: 500)),
            WindowListEntry(ownerPID: 10, layer: 0, bounds: CGRect(x: 10, y: 10, width: 200, height: 200))
        ]
        XCTAssertEqual(
            FocusedWindowFinder.frame(entries: entries, frontmostPID: 10),
            CGRect(x: 900, y: 80, width: 600, height: 500)
        )
    }

    func testIgnoresEmptyWindowsAndOtherApps() {
        let entries = [
            WindowListEntry(ownerPID: 10, layer: 0, bounds: .zero),
            WindowListEntry(ownerPID: 20, layer: 0, bounds: CGRect(x: 0, y: 0, width: 100, height: 100))
        ]
        XCTAssertNil(FocusedWindowFinder.frame(entries: entries, frontmostPID: 10))
    }

    func testFlipsCoreGraphicsRectToAppKitSpace() {
        let flipped = CoordinateFlip.appKitRect(fromDisplayRect: CGRect(x: 100, y: 50, width: 400, height: 300), primaryHeight: 1000)
        XCTAssertEqual(flipped, CGRect(x: 100, y: 650, width: 400, height: 300))
    }

    func testParsesAWindowListEntryFromTheSystemDictionary() {
        let info: [String: Any] = [
            WindowListKey.ownerPID.rawValue: NSNumber(value: 42),
            WindowListKey.layer.rawValue: NSNumber(value: 0),
            WindowListKey.bounds.rawValue: ["X": 10, "Y": 20, "Width": 300, "Height": 200] as NSDictionary
        ]
        XCTAssertEqual(
            WindowListEntry(info: info),
            WindowListEntry(ownerPID: 42, layer: 0, bounds: CGRect(x: 10, y: 20, width: 300, height: 200))
        )
    }

    func testRejectsAnIncompleteDictionary() {
        XCTAssertNil(WindowListEntry(info: [WindowListKey.layer.rawValue: NSNumber(value: 0)]))
    }
}
