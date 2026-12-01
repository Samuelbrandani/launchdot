import XCTest
import CoreGraphics
@testable import LaunchdotUI

final class MoonGeometryTests: XCTestCase {
    private let center = CGPoint(x: 50, y: 40)
    private let radius: CGFloat = 10

    func testZeroIlluminationIsEmpty() {
        let path = MoonGeometry.litPath(illumination: 0, radius: radius, center: center)
        XCTAssertTrue(path.isEmpty)
    }

    func testCrescentStaysOnTheRightOfTheCenterLine() {
        let box = MoonGeometry.litPath(illumination: 0.25, radius: radius, center: center).boundingBox
        XCTAssertEqual(box.minX, center.x, accuracy: 0.05)
        XCTAssertEqual(box.maxX, center.x + radius, accuracy: 0.05)
        XCTAssertEqual(box.minY, center.y - radius, accuracy: 0.05)
        XCTAssertEqual(box.maxY, center.y + radius, accuracy: 0.05)
    }

    func testGibbousExtendsLeftOfTheCenterLine() {
        let box = MoonGeometry.litPath(illumination: 0.75, radius: radius, center: center).boundingBox
        XCTAssertEqual(box.minX, center.x - radius * 0.5, accuracy: 0.05)
        XCTAssertEqual(box.maxX, center.x + radius, accuracy: 0.05)
    }

    func testFullIsTheWholeDisc() {
        let box = MoonGeometry.litPath(illumination: 1, radius: radius, center: center).boundingBox
        XCTAssertEqual(box, CGRect(x: 40, y: 30, width: 20, height: 20))
    }
}
