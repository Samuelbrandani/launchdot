import XCTest
import CoreGraphics
@testable import LaunchdotUI

final class MoonGeometryTests: XCTestCase {
    private let center = CGPoint(x: 50, y: 40)
    private let radius: CGFloat = 10
    private let sheetCenter = CGPoint(x: 36, y: 36)
    private let sheetRadius: CGFloat = 34

    private func elementCount(_ path: CGPath) -> Int {
        var count = 0
        path.applyWithBlock { _ in count += 1 }
        return count
    }

    func testZeroIlluminationEnclosesNothing() {
        let path = MoonGeometry.litPath(illumination: 0, radius: radius, center: center)
        XCTAssertFalse(path.contains(CGPoint(x: center.x + radius / 2, y: center.y)))
        XCTAssertFalse(path.contains(CGPoint(x: center.x - radius / 2, y: center.y)))
    }

    func testCrescentLiesOnTheLitSideOfTheTerminator() {
        let path = MoonGeometry.litPath(illumination: 0.25, radius: radius, center: center)
        XCTAssertTrue(path.contains(CGPoint(x: center.x + radius * 0.9, y: center.y)))
        XCTAssertFalse(path.contains(CGPoint(x: center.x + radius * 0.2, y: center.y)))
        XCTAssertFalse(path.contains(CGPoint(x: center.x - radius * 0.5, y: center.y)))
    }

    func testGibbousExtendsPastTheCenterLine() {
        let box = MoonGeometry.litPath(illumination: 0.75, radius: radius, center: center).boundingBoxOfPath
        XCTAssertEqual(box.minX, center.x - radius * 0.5, accuracy: 0.05)
        XCTAssertEqual(box.maxX, center.x + radius, accuracy: 0.05)
    }

    func testFullCoversTheWholeDisc() {
        let path = MoonGeometry.litPath(illumination: 1, radius: radius, center: center)
        XCTAssertTrue(path.contains(center))
        XCTAssertTrue(path.contains(CGPoint(x: center.x - radius * 0.9, y: center.y)))
        XCTAssertEqual(path.boundingBoxOfPath.width, radius * 2, accuracy: 0.05)
    }

    func testEveryIlluminationHasTheSameStructureSoPhasesMorph() {
        let counts = Set(stride(from: 0.0, through: 1.0, by: 0.05).map {
            elementCount(MoonGeometry.litPath(illumination: $0, radius: radius, center: center))
        })
        XCTAssertEqual(counts.count, 1)
    }

    func testLeftEdgeLightsTheRightHalfWhichIsTheVisibleOne() {
        let box = MoonGeometry.litPath(illumination: 0.25, radius: radius, center: center, on: .left).boundingBoxOfPath
        XCTAssertEqual(box.minX, center.x, accuracy: 0.05)
        XCTAssertEqual(box.maxX, center.x + radius, accuracy: 0.05)
    }

    func testRightEdgeMirrorsTheLitSideTowardTheScreen() {
        let box = MoonGeometry.litPath(illumination: 0.25, radius: radius, center: center, on: .right).boundingBoxOfPath
        XCTAssertEqual(box.minX, center.x - radius, accuracy: 0.05)
        XCTAssertEqual(box.maxX, center.x, accuracy: 0.05)
    }

    func testMoonlightCratersFollowTheBrandSheet() {
        let box = MoonGeometry.craterPath(.moonlight, radius: sheetRadius, center: sheetCenter).boundingBoxOfPath
        XCTAssertEqual(box.minX, 20, accuracy: 0.01)
        XCTAssertEqual(box.maxX, 48, accuracy: 0.01)
        XCTAssertEqual(box.minY, 20, accuracy: 0.01)
        XCTAssertEqual(box.maxY, 52, accuracy: 0.01)
    }

    func testEclipseHasOneCraterUpperLeft() {
        let box = MoonGeometry.craterPath(.eclipse, radius: sheetRadius, center: sheetCenter).boundingBoxOfPath
        XCTAssertEqual(box.minX, 20, accuracy: 0.01)
        XCTAssertEqual(box.minY, 40, accuracy: 0.01)
        XCTAssertEqual(box.width, 12, accuracy: 0.01)
    }

    func testCratersFlipWithAYDownCanvas() {
        let box = MoonGeometry.craterPath(.eclipse, radius: sheetRadius, center: sheetCenter, yAxis: .down).boundingBoxOfPath
        XCTAssertEqual(box.minY, 20, accuracy: 0.01)
    }

    func testCratersMirrorWithTheEdge() {
        let box = MoonGeometry.craterPath(.eclipse, radius: sheetRadius, center: sheetCenter, on: .right).boundingBoxOfPath
        XCTAssertEqual(box.minX, 40, accuracy: 0.01)
        XCTAssertEqual(box.maxX, 52, accuracy: 0.01)
    }

    func testNoCratersIsEmpty() {
        XCTAssertTrue(MoonGeometry.craterPath(.none, radius: sheetRadius, center: sheetCenter).isEmpty)
    }

    func testRimWidthScalesFromTheBrandSheet() {
        XCTAssertEqual(MoonGeometry.rimWidth(radius: 34), 2, accuracy: 0.0001)
        XCTAssertEqual(MoonGeometry.rimWidth(radius: 10), 1, accuracy: 0.0001)
    }
}
