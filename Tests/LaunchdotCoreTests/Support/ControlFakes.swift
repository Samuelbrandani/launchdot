import Foundation
@testable import LaunchdotCore

final class FakeControlHandler: ControlHandler, @unchecked Sendable {
    private let received = LockedValue<[ControlRequest]>([])
    private let reply: @Sendable (ControlRequest) async -> ControlResponse

    init(reply: @escaping @Sendable (ControlRequest) async -> ControlResponse = { _ in .sessions([]) }) {
        self.reply = reply
    }

    var requests: [ControlRequest] { received.value }

    func handle(_ request: ControlRequest) async -> ControlResponse {
        received.mutate { $0.append(request) }
        return await reply(request)
    }
}

final class ShortTempDirectory {
    let url: URL

    init() throws {
        let suffix = UUID().uuidString.prefix(8)
        url = URL(fileURLWithPath: "/tmp/ld-\(suffix)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    var socketURL: URL {
        url.appendingPathComponent("s.sock")
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
