import FlutterMacOS
import Cocoa
import XCTest
@testable import Lockora

class RunnerTests: XCTestCase {

  @MainActor
  func testClearOnlyOwnsTheOriginalClipboardWrite() {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let clipboard = LockoraClipboard(board)
    XCTAssertTrue(clipboard.copy("example"))
    clipboard.clear()
    XCTAssertNil(board.string(forType: .string))

    XCTAssertTrue(clipboard.copy("example"))
    board.clearContents()
    board.setString("example", forType: .string)
    clipboard.clear()
    XCTAssertEqual(board.string(forType: .string), "example")
  }

  @MainActor
  func testCloseAndDockReopenKeepTheFlutterWindow() throws {
    let delegate = try XCTUnwrap(NSApp.delegate as? FlutterAppDelegate)
    let window = try XCTUnwrap(delegate.mainFlutterWindow)
    let controller = try XCTUnwrap(window.contentViewController)
    guard !delegate.applicationShouldTerminateAfterLastWindowClosed(NSApp) else {
      return XCTFail("Closing the window would terminate the unlocked session")
    }

    window.makeKeyAndOrderFront(nil)
    let button = try XCTUnwrap(window.standardWindowButton(.closeButton))
    button.performClick(nil)
    XCTAssertFalse(window.isVisible)
    _ = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
    XCTAssertTrue(window.isVisible)
    XCTAssertTrue(window.contentViewController === controller)
  }

  func testExample() {
    // If you add code to the Runner application, consider adding tests here.
    // See https://developer.apple.com/documentation/xctest for more information about using XCTest.
  }

}
