import XCTest
@testable import LaunchdotCore

final class ProjectCatalogTests: XCTestCase {
    private func makeCatalog(
        _ temp: TempDirectory,
        roots: [String] = ["ws"],
        extras: [String] = [],
        depth: Int = 4,
        detectors: [any ProjectDetector] = [MarkerDetector()]
    ) throws -> ProjectCatalog {
        for root in roots {
            try temp.makeDirectory(root)
        }
        return ProjectCatalog(
            roots: roots.map { temp.path($0) },
            extraProjects: extras.map { temp.path($0) },
            detectors: detectors,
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

    private func makeGatedCatalog(_ temp: TempDirectory, roots: [String], gate: DetectionGate) throws -> ProjectCatalog {
        for root in roots {
            try temp.makeDirectory(root)
        }
        return ProjectCatalog(
            roots: roots.map { temp.path($0) },
            extraProjects: [],
            detectors: [GatedDetector(gate: gate)],
            cacheURL: temp.path("cache/catalog.json"),
            scanDepth: 4
        )
    }

    func testAddDuringInFlightScanIsNotDropped() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/\(GatedDetector.gatedFolderName)")
        try temp.marker("elsewhere/gamma")
        let gate = DetectionGate()
        let catalog = try makeGatedCatalog(temp, roots: ["ws"], gate: gate)

        let scanning = Task { await catalog.scan() }
        try await eventually { await gate.entered }
        let adding = Task { await catalog.add(folder: temp.path("elsewhere/gamma")) }
        try await Task.sleep(for: .milliseconds(150))
        await gate.open()
        await scanning.value
        await adding.value

        let names = await catalog.entries.map(\.project.name)
        XCTAssertEqual(names, ["gamma", GatedDetector.gatedFolderName])
        let data = try Data(contentsOf: temp.path("cache/catalog.json"))
        let file = try JSONDecoder().decode(CatalogCacheFile.self, from: data)
        XCTAssertEqual(file.entries.map(\.project.name), ["gamma", GatedDetector.gatedFolderName])
    }

    func testCancelledScanStopsWalkingAndKeepsPreviousSnapshot() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/kept")
        try temp.marker("ws2/other")
        let gate = DetectionGate()
        let catalog = try makeGatedCatalog(temp, roots: ["ws", "ws2"], gate: gate)
        await gate.open()
        await catalog.scan()
        let before = await catalog.entries
        let cacheBefore = try Data(contentsOf: temp.path("cache/catalog.json"))

        let blocked = DetectionGate()
        try temp.remove("ws/kept")
        try temp.marker("ws/\(GatedDetector.gatedFolderName)")
        let slowCatalog = try makeGatedCatalog(temp, roots: ["ws", "ws2"], gate: blocked)
        let scanning = Task { await slowCatalog.scan() }
        try await eventually { await blocked.entered }
        scanning.cancel()
        await blocked.open()
        await scanning.value

        let visited = await blocked.visited
        XCTAssertFalse(visited.contains("ws2"))
        XCTAssertFalse(visited.contains("other"))
        let after = await slowCatalog.entries
        XCTAssertEqual(after, before)
        let cacheAfter = try Data(contentsOf: temp.path("cache/catalog.json"))
        XCTAssertEqual(cacheAfter, cacheBefore)
    }

    func testChangeBatchAddsAndRemovesOnlyAffectedProjects() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/keep")
        try temp.marker("ws/doomed")
        let catalog = try makeCatalog(temp)
        await catalog.scan()

        try temp.marker("ws/group/fresh")
        try temp.remove("ws/doomed")
        await catalog.handle(changes: [
            ChangeEvent(path: temp.path("ws/group").path, isDirectory: true),
            ChangeEvent(path: temp.path("ws/doomed").path, isDirectory: true)
        ])

        let names = await catalog.entries.map(\.project.name)
        XCTAssertEqual(names, ["fresh", "keep"])
    }

    func testRescanBelowADetectedCommandFolderHidesANewCommandFolderLikeTheFullScan() async throws {
        let manifest = #"{"name":"site","devDependencies":{"vite":"^5.4.0"}}"#
        let temp = try TempDirectory()
        try temp.write("ws/web/package.json", manifest)
        try temp.flutterProject("ws/web/apps/mobile")
        let catalog = try makeCatalog(temp, detectors: ProviderRouter.detectors)
        await catalog.scan()
        let before = await Set(catalog.entries.map(\.project.root.lastPathComponent))
        XCTAssertEqual(before, ["mobile", "web"] as Set)

        try temp.remove("ws/web/apps/mobile")
        try temp.write("ws/web/apps/mobile/package.json", manifest)
        await catalog.handle(changes: [
            ChangeEvent(path: temp.path("ws/web/apps/mobile/package.json").path, isDirectory: false)
        ])

        let after = await catalog.entries.map(\.project.root.lastPathComponent)
        XCTAssertEqual(after, ["web"])
    }

    func testRootRescanKeepsExtraProjectDeeperThanScanDepth() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/top")
        try temp.marker("ws/a/b/c/d/e")
        let catalog = try makeCatalog(temp, extras: ["ws/a/b/c/d/e"], depth: 4)
        await catalog.scan()
        let before = await catalog.entries.map(\.project.name)
        XCTAssertEqual(before, ["e", "top"])

        await catalog.handle(changes: [
            ChangeEvent(path: temp.path("ws").path, isDirectory: true, mustScanSubtree: true)
        ])

        let after = await catalog.entries.map(\.project.name)
        XCTAssertEqual(after, ["e", "top"])
    }

    func testOuterRootRescanKeepsNestedRootProjectDeeperThanScanDepth() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/top")
        try temp.marker("ws/inner/a/b/c/deep")
        let catalog = try makeCatalog(temp, roots: ["ws", "ws/inner"], depth: 4)
        await catalog.scan()
        let before = await catalog.entries.map(\.project.name)
        XCTAssertEqual(before, ["deep", "top"])

        await catalog.handle(changes: [
            ChangeEvent(path: temp.path("ws").path, isDirectory: true, mustScanSubtree: true)
        ])

        let after = await catalog.entries.map(\.project.name)
        XCTAssertEqual(after, ["deep", "top"])
    }

    func testChangeInsideBrokenConfigFolderDoesNotSurfaceNestedProjects() async throws {
        let temp = try TempDirectory()
        try temp.write("ws/bad/\(ConfigLoader.fileName)", "targets: [")
        let catalog = try makeCatalog(temp)
        await catalog.scan()

        try temp.marker("ws/bad/nested")
        await catalog.handle(changes: [
            ChangeEvent(path: temp.path("ws/bad/nested").path, isDirectory: true)
        ])

        let entries = await catalog.entries
        XCTAssertTrue(entries.isEmpty)
        let failures = await catalog.configFailures
        XCTAssertEqual(failures.map(\.folder.path), [temp.path("ws/bad").path])
    }

    func testChangeBatchWithIrrelevantEventsDoesNotPublish() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/app")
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
        await catalog.handle(changes: [
            ChangeEvent(path: temp.path("ws/app/lib/src/a.dart").path, isDirectory: false),
            ChangeEvent(path: temp.path("ws/app/build/out.bin").path, isDirectory: false)
        ])
        try await Task.sleep(for: .milliseconds(150))
        consumer.cancel()

        XCTAssertEqual(received.value, 1)
    }

    func testChangedConfigFileRefreshesTargetsOfKnownProject() async throws {
        let temp = try TempDirectory()
        try temp.write("ws/app/\(ConfigLoader.fileName)", "targets:\n  dev: { flavor: dev }\n")
        let catalog = try makeCatalog(temp)
        await catalog.scan()

        try temp.write("ws/app/\(ConfigLoader.fileName)", "targets:\n  dev: { flavor: dev }\n  prod: { flavor: prod }\n")
        await catalog.handle(changes: [
            ChangeEvent(path: temp.path("ws/app/\(ConfigLoader.fileName)").path, isDirectory: false)
        ])

        let targets = await catalog.entries.first?.targets.map(\.name)
        XCTAssertEqual(targets, ["dev", "prod"])
    }

    func testFSEventsWatcherPicksUpANewProject() async throws {
        let temp = try TempDirectory()
        let catalog = try makeCatalog(temp)
        await catalog.startWatching()
        try await Task.sleep(for: .milliseconds(500))

        try temp.marker("ws/fresh")

        try await eventually(timeout: .seconds(20)) {
            await catalog.entries.map(\.project.name) == ["fresh"]
        }
        await catalog.stopWatching()
    }

    func testStopWatchingEndsDelivery() async throws {
        let temp = try TempDirectory()
        let catalog = try makeCatalog(temp)
        await catalog.startWatching()
        await catalog.stopWatching()
        try temp.marker("ws/late")
        try await Task.sleep(for: .seconds(3))
        let count = await catalog.entries.count
        XCTAssertEqual(count, 0)
    }
}
