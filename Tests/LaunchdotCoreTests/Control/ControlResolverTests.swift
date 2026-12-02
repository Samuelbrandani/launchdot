import XCTest
@testable import LaunchdotCore

final class ControlResolverTests: XCTestCase {
    private let isa = ControlFixtures.detected("isa-atende", root: "/work/isa", targets: ["dev", "stage"])
    private let demo = ControlFixtures.detected("demo", root: "/work/demo")

    private func code(_ body: () throws -> Void) -> ControlErrorCode? {
        do {
            try body()
            return nil
        } catch let error as ControlError {
            return error.code
        } catch {
            return nil
        }
    }

    private func project(_ reference: String? = nil, cwd: String? = nil, entries: [DetectedProject], recent: [Project] = []) throws -> DetectedProject {
        try ControlResolver.project(reference: reference, workingDirectory: cwd, entries: entries, recent: recent)
    }

    func testReferenceMatchesNameIgnoringCase() throws {
        XCTAssertEqual(try project("ISA-Atende", entries: [isa, demo]).project.name, "isa-atende")
    }

    func testReferenceMatchesRootPath() throws {
        XCTAssertEqual(try project("/work/demo/", entries: [isa, demo]).project.name, "demo")
    }

    func testPathReferenceInsideAProjectResolvesToIt() throws {
        XCTAssertEqual(try project("/work/isa/lib", cwd: "/work/demo", entries: [isa, demo]).project.name, "isa-atende")
    }

    func testPathReferenceOutsideEveryProjectIsNotFoundEvenWithRecents() {
        XCTAssertEqual(code { _ = try project("/tmp/elsewhere", cwd: "/work/demo", entries: [isa, demo], recent: [demo.project]) }, .projectNotFound)
        XCTAssertEqual(code { _ = try project("/tmp/elsewhere", entries: [demo]) }, .projectNotFound)
    }

    func testUnknownReferenceListsKnownProjects() {
        XCTAssertThrowsError(try project("nope", entries: [isa, demo])) {
            let error = $0 as? ControlError
            XCTAssertEqual(error?.code, .projectNotFound)
            XCTAssertEqual(error?.details, ["isa-atende", "demo"])
        }
    }

    func testDeepestEnclosingProjectWins() throws {
        let outer = ControlFixtures.detected("outer", root: "/work/mono")
        let inner = ControlFixtures.detected("inner", root: "/work/mono/tools/cli")
        XCTAssertEqual(try project(cwd: "/work/mono/tools/cli/lib", entries: [outer, inner]).project.name, "inner")
        XCTAssertEqual(try project(cwd: "/work/mono/docs", entries: [outer, inner]).project.name, "outer")
    }

    func testPathBoundariesAreRespected() throws {
        let short = ControlFixtures.detected("proj", root: "/a/proj")
        let long = ControlFixtures.detected("project2", root: "/a/project2")
        XCTAssertEqual(try project(cwd: "/a/project2/lib", entries: [short, long]).project.name, "project2")
        XCTAssertEqual(code { _ = try project(cwd: "/a/proj-extras", entries: [short, long]) }, .ambiguousProject)
    }

    func testRunDirectoryDisambiguatesProjectsSharingARoot() throws {
        let api = ControlFixtures.detected("api", root: "/work/mono", workingDirectory: "services/api")
        let web = ControlFixtures.detected("web", root: "/work/mono", workingDirectory: "apps/web")
        XCTAssertEqual(try project(cwd: "/work/mono/apps/web/lib", entries: [api, web]).project.name, "web")
    }

    func testSharedRootWithoutRunDirectoryMatchIsAmbiguous() {
        let api = ControlFixtures.detected("api", root: "/work/mono", workingDirectory: "services/api")
        let web = ControlFixtures.detected("web", root: "/work/mono", workingDirectory: "apps/web")
        XCTAssertEqual(code { _ = try project(cwd: "/work/mono", entries: [api, web]) }, .ambiguousProject)
    }

    func testSharedNameIsNarrowedByWorkingDirectory() throws {
        let first = ControlFixtures.detected("app", root: "/work/one")
        let second = ControlFixtures.detected("app", root: "/work/two")
        XCTAssertEqual(try project("app", cwd: "/work/two/lib", entries: [first, second]).project.root.path, "/work/two")
        XCTAssertEqual(code { _ = try project("app", entries: [first, second]) }, .ambiguousProject)
    }

    func testRecentProjectIsUsedWithoutHint() throws {
        XCTAssertEqual(try project(entries: [isa, demo], recent: [demo.project]).project.name, "demo")
    }

    func testSingleKnownProjectIsTheDefault() throws {
        XCTAssertEqual(try project(entries: [demo]).project.name, "demo")
    }

    func testSeveralProjectsWithoutHintAreAmbiguous() {
        XCTAssertEqual(code { _ = try project(entries: [isa, demo]) }, .ambiguousProject)
    }

    func testEmptyCatalogReportsProjectNotFound() {
        XCTAssertEqual(code { _ = try project(entries: []) }, .projectNotFound)
    }

    func testSymlinkedWorkingDirectoryIsResolved() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("ld-res-\(UUID().uuidString)")
        let real = base.appendingPathComponent("real")
        try FileManager.default.createDirectory(at: real.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: base.appendingPathComponent("link"), withDestinationURL: real)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        let entry = ControlFixtures.detected("linked", root: real.path)
        let found = try project(cwd: base.appendingPathComponent("link/sub").path, entries: [entry, demo])
        XCTAssertEqual(found.project.name, "linked")
    }

    func testTargetByNameIgnoringCase() throws {
        XCTAssertEqual(try ControlResolver.target(reference: "STAGE", in: isa, last: nil).name, "stage")
    }

    func testUnknownTargetListsNames() {
        XCTAssertThrowsError(try ControlResolver.target(reference: "prod", in: isa, last: nil)) {
            let error = $0 as? ControlError
            XCTAssertEqual(error?.code, .targetNotFound)
            XCTAssertEqual(error?.details, ["dev", "stage"])
        }
    }

    func testTargetDefaults() throws {
        XCTAssertEqual(try ControlResolver.target(reference: nil, in: isa, last: LastSelection(targetName: "stage", deviceId: "x")).name, "stage")
        XCTAssertEqual(try ControlResolver.target(reference: nil, in: isa, last: nil).name, "dev")
        XCTAssertEqual(try ControlResolver.target(reference: nil, in: demo, last: nil).name, "default")
        let withDefault = ControlFixtures.detected("x", root: "/x", targets: ["dev", "default", "prod"])
        XCTAssertEqual(try ControlResolver.target(reference: nil, in: withDefault, last: nil).name, "default")
    }

    private let iPhone = ControlFixtures.device("sim-1", name: "iPhone 17")
    private let iPhonePro = ControlFixtures.device("sim-2", name: "iPhone 17 Pro")
    private let pixel = ControlFixtures.device("emu-1", name: "Pixel 8", platform: .android, kind: .emulator)

    func testDeviceMatchingOrder() throws {
        let devices = [iPhone, iPhonePro, pixel]
        XCTAssertEqual(try ControlResolver.device(reference: "sim-2", among: devices).id, "sim-2")
        XCTAssertEqual(try ControlResolver.device(reference: "iphone 17", among: devices).id, "sim-1")
        XCTAssertEqual(try ControlResolver.device(reference: "pixel", among: devices).id, "emu-1")
    }

    func testAmbiguousSubstringListsCandidates() {
        XCTAssertThrowsError(try ControlResolver.device(reference: "iphone", among: [iPhone, iPhonePro, pixel])) {
            let error = $0 as? ControlError
            XCTAssertEqual(error?.code, .ambiguousDevice)
            XCTAssertEqual(error?.details, ["iPhone 17 (sim-1)", "iPhone 17 Pro (sim-2)"])
        }
    }

    func testUnknownDevice() {
        XCTAssertEqual(code { _ = try ControlResolver.device(reference: "galaxy", among: [iPhone, pixel]) }, .deviceNotFound)
    }

    func testDeviceDefaultsToPreferredThenSingle() throws {
        XCTAssertEqual(try ControlResolver.device(reference: nil, among: [iPhone, pixel], preferredID: "emu-1").id, "emu-1")
        XCTAssertEqual(try ControlResolver.device(reference: nil, among: [iPhone]).id, "sim-1")
    }

    func testNoDevicesAndManyDevicesWithoutHint() {
        XCTAssertEqual(code { _ = try ControlResolver.device(reference: nil, among: []) }, .deviceNotFound)
        XCTAssertEqual(code { _ = try ControlResolver.device(reference: nil, among: [iPhone, pixel]) }, .noDeviceSelected)
    }

    private let first = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    private let second = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000002")!
    private let third = UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000003")!

    func testSessionPrefixMatching() throws {
        let ids = [first, second, third]
        XCTAssertEqual(try ControlResolver.session(reference: "bbbb", ids: ids, activeID: nil), third)
        XCTAssertEqual(try ControlResolver.session(reference: "AAAAAAAA-0000-0000-0000-000000000002", ids: ids, activeID: nil), second)
        XCTAssertEqual(code { _ = try ControlResolver.session(reference: "aaaaaaaa", ids: ids, activeID: nil) }, .ambiguousSession)
        XCTAssertEqual(code { _ = try ControlResolver.session(reference: "cccc", ids: ids, activeID: nil) }, .sessionNotFound)
    }

    func testSessionDefaults() throws {
        XCTAssertEqual(try ControlResolver.session(reference: nil, ids: [first, third], activeID: third), third)
        XCTAssertEqual(try ControlResolver.session(reference: "  ", ids: [first], activeID: nil), first)
        XCTAssertEqual(code { _ = try ControlResolver.session(reference: nil, ids: [], activeID: nil) }, .noActiveSession)
        XCTAssertEqual(code { _ = try ControlResolver.session(reference: nil, ids: [first, third], activeID: nil) }, .noActiveSession)
    }
}
