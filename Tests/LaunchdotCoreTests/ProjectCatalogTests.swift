import XCTest
@testable import LaunchdotCore

final class ProjectCatalogTests: XCTestCase {
    private func makeCatalog(
        _ temp: TempDirectory,
        roots: [String] = ["ws"],
        extras: [String] = [],
        depth: Int = 4
    ) throws -> ProjectCatalog {
        for root in roots {
            try temp.makeDirectory(root)
        }
        return ProjectCatalog(
            roots: roots.map { temp.path($0) },
            extraProjects: extras.map { temp.path($0) },
            detectors: [MarkerDetector()],
            cacheURL: temp.path("cache/catalog.json"),
            scanDepth: depth
        )
    }

    func testScanFindsProjectsSortedByName() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/zeta")
        try temp.marker("ws/Alpha")
        try temp.marker("ws/group/beta")
        let catalog = try makeCatalog(temp)

        await catalog.scan()

        let names = await catalog.entries.map(\.project.name)
        XCTAssertEqual(names, ["Alpha", "beta", "zeta"])
    }

    func testScanHonorsScanDepth() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/a/b")
        let shallow = try makeCatalog(temp, depth: 1)
        await shallow.scan()
        let shallowCount = await shallow.entries.count
        XCTAssertEqual(shallowCount, 0)

        let deep = try makeCatalog(temp, depth: 2)
        await deep.scan()
        let deepCount = await deep.entries.count
        XCTAssertEqual(deepCount, 1)
    }

    func testCacheServesEntriesBeforeScanAndScanDropsStaleOnes() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/alpha")
        try temp.marker("ws/beta")
        await (try makeCatalog(temp)).scan()

        let second = try makeCatalog(temp)
        let cachedNames = await second.entries.map(\.project.name)
        XCTAssertEqual(cachedNames, ["alpha", "beta"])

        try temp.remove("ws/beta")
        await second.scan()
        let names = await second.entries.map(\.project.name)
        XCTAssertEqual(names, ["alpha"])
    }

    func testCorruptCacheIsIgnored() async throws {
        let temp = try TempDirectory()
        try temp.write("cache/catalog.json", "not json")
        let catalog = try makeCatalog(temp)
        let count = await catalog.entries.count
        XCTAssertEqual(count, 0)
    }

    func testUpdatesStreamYieldsSnapshotThenChanges() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/one")
        let catalog = try makeCatalog(temp)

        var iterator = await catalog.updates().makeAsyncIterator()
        let initial = await iterator.next()
        await catalog.scan()
        let updated = await iterator.next()

        XCTAssertEqual(initial?.count, 0)
        XCTAssertEqual(updated?.map(\.project.name), ["one"])
    }

    func testUnchangedScanDoesNotPublish() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/one")
        let catalog = try makeCatalog(temp)
        await catalog.scan()

        let received = LockedValue(0)
        let stream = await catalog.updates()
        let consumer = Task {
            for await _ in stream {
                received.mutate { $0 += 1 }
            }
        }
        try await eventually { received.value == 1 }
        await catalog.scan()
        try await Task.sleep(for: .milliseconds(150))
        consumer.cancel()

        XCTAssertEqual(received.value, 1)
    }

    func testAddFolderOutsideRootsSurvivesLaterScans() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/inside")
        try temp.marker("elsewhere/gamma")
        let catalog = try makeCatalog(temp)
        await catalog.scan()

        await catalog.add(folder: temp.path("elsewhere/gamma"))
        let afterAdd = await catalog.entries.map(\.project.name)
        XCTAssertEqual(afterAdd, ["gamma", "inside"])

        await catalog.scan()
        let afterScan = await catalog.entries.map(\.project.name)
        XCTAssertEqual(afterScan, ["gamma", "inside"])
    }

    func testExtraProjectsAreScannedFromTheStart() async throws {
        let temp = try TempDirectory()
        try temp.marker("elsewhere/gamma")
        let catalog = try makeCatalog(temp, roots: ["ws"], extras: ["elsewhere/gamma"])
        await catalog.scan()
        let names = await catalog.entries.map(\.project.name)
        XCTAssertEqual(names, ["gamma"])
    }

    func testEntriesReachDiskCacheWithTargets() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/one")
        await (try makeCatalog(temp)).scan()

        let data = try Data(contentsOf: temp.path("cache/catalog.json"))
        let file = try JSONDecoder().decode(CatalogCacheFile.self, from: data)
        XCTAssertEqual(file.entries.map(\.project.name), ["one"])
        XCTAssertEqual(file.entries.first?.targets, [Target(name: "default")])
    }

    func testBrokenConfigIsExposedAsFailure() async throws {
        let temp = try TempDirectory()
        try temp.write("ws/bad/\(ConfigLoader.fileName)", "targets: [")
        let catalog = try makeCatalog(temp)

        await catalog.scan()

        let failures = await catalog.configFailures
        XCTAssertEqual(failures.map(\.folder.path), [temp.path("ws/bad").path])
        let entries = await catalog.entries
        XCTAssertTrue(entries.isEmpty)
    }
}
