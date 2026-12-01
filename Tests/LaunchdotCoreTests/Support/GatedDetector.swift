import Foundation
@testable import LaunchdotCore

actor DetectionGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private(set) var entered = false
    private(set) var visited: [String] = []

    func visit(_ name: String) {
        visited.append(name)
    }

    func wait() async {
        entered = true
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters = []
        pending.forEach { $0.resume() }
    }
}

struct GatedDetector: ProjectDetector {
    static let gatedFolderName = "slow"

    let gate: DetectionGate
    private let inner = MarkerDetector()

    init(gate: DetectionGate) {
        self.gate = gate
    }

    func detect(at root: URL) async -> DetectedProject? {
        await gate.visit(root.lastPathComponent)
        if root.lastPathComponent == Self.gatedFolderName {
            await gate.wait()
        }
        return await inner.detect(at: root)
    }
}
