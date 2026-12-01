import XCTest
@testable import LaunchdotCore

final class MachineMessageTests: XCTestCase {
    func testPlainTextIsNotProtocol() {
        XCTAssertNil(MachineParser.parse("Launching lib/main.dart on iPhone in debug mode..."))
    }

    func testMalformedJsonIsNotProtocol() {
        XCTAssertNil(MachineParser.parse("[{oops"))
    }

    func testAppStart() {
        let line = #"[{"event":"app.start","params":{"appId":"a1","deviceId":"d","directory":"/x","supportsRestart":true}}]"#
        XCTAssertEqual(MachineParser.parse(line), .appStart(appId: "a1"))
    }

    func testAppStarted() {
        XCTAssertEqual(MachineParser.parse(#"[{"event":"app.started","params":{"appId":"a1"}}]"#), .appStarted(appId: "a1"))
    }

    func testAppProgress() {
        let line = #"[{"event":"app.progress","params":{"appId":"a1","id":"1","progressId":null,"message":"Running Gradle task 'assembleDevDebug'...","finished":false}}]"#
        XCTAssertEqual(MachineParser.parse(line), .appProgress(message: "Running Gradle task 'assembleDevDebug'...", finished: false))
    }

    func testAppProgressWithoutFinishedDefaultsToFalse() {
        let line = #"[{"event":"app.progress","params":{"appId":"a1","message":"Syncing files..."}}]"#
        XCTAssertEqual(MachineParser.parse(line), .appProgress(message: "Syncing files...", finished: false))
    }

    func testWebLaunchUrl() {
        let line = #"[{"event":"app.webLaunchUrl","params":{"url":"http://localhost:8080","launched":false}}]"#
        XCTAssertEqual(MachineParser.parse(line), .webLaunchURL(URL(string: "http://localhost:8080")!))
    }

    func testAppLogWithBooleanError() {
        let line = #"[{"event":"app.log","params":{"appId":"a1","log":"flutter: hello","error":true}}]"#
        XCTAssertEqual(MachineParser.parse(line), .appLog("flutter: hello"))
    }

    func testDaemonLogMessage() {
        let line = #"[{"event":"daemon.logMessage","params":{"level":"error","message":"Gradle build failed"}}]"#
        XCTAssertEqual(MachineParser.parse(line), .daemonLog("Gradle build failed"))
    }

    func testAppStopWithError() {
        let line = #"[{"event":"app.stop","params":{"appId":"a1","error":"Device disconnected"}}]"#
        XCTAssertEqual(MachineParser.parse(line), .appStop(appId: "a1", error: "Device disconnected"))
    }

    func testAppStopWithoutError() {
        XCTAssertEqual(MachineParser.parse(#"[{"event":"app.stop","params":{"appId":"a1"}}]"#), .appStop(appId: "a1", error: nil))
    }

    func testSuccessfulResponse() {
        XCTAssertEqual(MachineParser.parse(#"[{"id":3,"result":{"code":0,"message":""}}]"#), .response(id: 3, error: nil))
    }

    func testFailedResponse() {
        XCTAssertEqual(MachineParser.parse(#"[{"id":4,"error":"Hot reload rejected","trace":"..."}]"#), .response(id: 4, error: "Hot reload rejected"))
    }

    func testUnknownEvent() {
        XCTAssertEqual(MachineParser.parse(#"[{"event":"daemon.connected","params":{"version":"0.6.1","pid":1}}]"#), .other(event: "daemon.connected"))
    }

    func testIncomingRequestFromToolIsIgnoredAsOther() {
        XCTAssertEqual(MachineParser.parse(#"[{"id":9,"method":"app.exposeUrl","params":{"url":"x"}}]"#), .other(event: "app.exposeUrl"))
    }
}
