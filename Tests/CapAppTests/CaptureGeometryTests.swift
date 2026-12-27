import AppKit
import XCTest
@testable import CapApp

final class CaptureGeometryTests: XCTestCase {
    func testPointerOnUpperLeftDisplayKeepsItsActualLocationNearEdges() throws {
        let appKitFrame = CGRect(x: -1440, y: 1080, width: 1440, height: 900)
        let quartzFrame = CGRect(x: -1440, y: -900, width: 1440, height: 900)
        let cursor = CGPoint(x: -1430, y: 1100)
        let rect = ScreenRegion.aroundPointer(cursor, on: appKitFrame)
        let pointer = ScreenRegion.localPointer(cursor, on: appKitFrame)
        let result = try ScreenRegion.coordinates(for: rect, on: quartzFrame, pointer: pointer)
        XCTAssertEqual(result.bounds, CGRect(x: -1440, y: -640, width: 960, height: 640))
        XCTAssertEqual(result.anchor, CGPoint(x: -1430, y: -20))
    }

    func testRegionAndDisplayAnchorsUseGlobalPoints() throws {
        let display = CGRect(x: 1920, y: 300, width: 1200, height: 1900)
        let selection = CGRect(x: 25.5, y: 150, width: 500, height: 220)
        let result = try ScreenRegion.coordinates(for: selection, on: display)
        XCTAssertEqual(result.bounds, CGRect(x: 1945.5, y: 450, width: 500, height: 220))
        XCTAssertEqual(result.anchor, CGPoint(x: 2195.5, y: 560))
        let full = try ScreenRegion.coordinates(for: CGRect(origin: .zero, size: display.size), on: display)
        XCTAssertEqual(full.bounds, display)
        XCTAssertEqual(full.anchor, CGPoint(x: display.midX, y: display.midY))
    }

    func testRejectsStaleOrTinySelectionsWithoutCapturingMoreContent() {
        let display = CGRect(x: 0, y: 0, width: 1200, height: 800)
        for rect in [CGRect.zero, CGRect(x: 0, y: 0, width: 11, height: 300),
                     CGRect(x: -1, y: 100, width: 60, height: 40),
                     CGRect(x: 800, y: 700, width: 400, height: 101)] {
            XCTAssertThrowsError(try ScreenRegion.coordinates(for: rect, on: display))
        }
        let region = CGRect(x: 200, y: 200, width: 120, height: 120)
        XCTAssertThrowsError(try ScreenRegion.coordinates(for: region, on: display, pointer: .zero))
    }

    func testRetinaCaptureMaintainsNativeResolutionWithinPixelBudget() {
        let size = CGSize(width: 2560, height: 1440)
        XCTAssertEqual(ScreenRegion.pixelSize(for: size, scale: 1), size)
        XCTAssertEqual(ScreenRegion.pixelSize(for: size, scale: 2), CGSize(width: 5120, height: 2880))
        XCTAssertEqual(ScreenRegion.pixelSize(for: CGSize(width: 4100, height: 4100), scale: 2),
                       CGSize(width: 3840, height: 3840))
        XCTAssertEqual(ScreenRegion.pixelSize(for: CGSize(width: 2400, height: 4800), scale: 2),
                       CGSize(width: 2560, height: 5120))
        XCTAssertEqual(ScreenRegion.pixelSize(for: .zero, scale: 2), .zero)
    }

    func testSelectionCanBeDrawnBackwardsAndMovedUpToTheEdge() {
        let bounds = CGRect(x: 0, y: 0, width: 900, height: 600)
        var drag = RegionSelection(at: CGPoint(x: 600, y: 450))
        drag.update(to: CGPoint(x: 180, y: 170), within: bounds, moving: false, square: false)
        XCTAssertEqual(drag.rect, CGRect(x: 180, y: 170, width: 420, height: 280))
        drag.update(to: CGPoint(x: -100, y: 900), within: bounds, moving: true, square: false)
        XCTAssertEqual(drag.rect, CGRect(x: 0, y: 320, width: 420, height: 280))
        drag.update(to: CGPoint(x: -100, y: 900), within: bounds, moving: false, square: false)
        XCTAssertEqual(drag.rect, CGRect(x: 0, y: 320, width: 420, height: 280))
    }

    func testShiftSelectionRemainsSquareAtDisplayEdge() {
        let bounds = CGRect(x: 0, y: 0, width: 900, height: 600)
        var drag = RegionSelection(at: CGPoint(x: 600, y: 450))
        drag.update(to: CGPoint(x: 850, y: 475), within: bounds, moving: false, square: true)
        XCTAssertEqual(drag.rect, CGRect(x: 600, y: 450, width: 150, height: 150))
        drag.update(to: CGPoint(x: -200, y: 120), within: bounds, moving: false, square: true)
        XCTAssertEqual(drag.rect, CGRect(x: 150, y: 0, width: 450, height: 450))
    }

    func testOnlyFrontmostVisibleWindowAtAnchorCanProvideContext() {
        let frame = CGRect(x: -1250, y: 50, width: 700, height: 800)
        let anchor = CGPoint(x: -950, y: 350)
        func window(_ id: Int, _ pid: Int, layer: Int = 0, alpha: Double = 1) -> [String: Any] {
            [kCGWindowOwnerPID as String: NSNumber(value: pid),
             kCGWindowNumber as String: NSNumber(value: id),
             kCGWindowBounds as String: frame.dictionaryRepresentation,
             kCGWindowLayer as String: layer, kCGWindowAlpha as String: NSNumber(value: alpha)]
        }
        let front = window(2, 23)
        let behind = window(3, 24)
        XCTAssertEqual(CaptureService.contextWindow(in: [window(1, 22, alpha: 0), front, behind],
                                                    at: anchor, excluding: 30),
                       .init(id: 2, processID: 23, frame: frame))
        XCTAssertNil(CaptureService.contextWindow(in: [front, behind], at: .zero, excluding: 30))
        XCTAssertNil(CaptureService.contextWindow(in: [front, behind], at: anchor, excluding: 23))
        XCTAssertNil(CaptureService.contextWindow(in: [window(1, 22, alpha: 0.5), front], at: anchor, excluding: 30))
        XCTAssertNil(CaptureService.contextWindow(in: [window(1, 22, layer: 10), front], at: anchor, excluding: 30))
    }
}
