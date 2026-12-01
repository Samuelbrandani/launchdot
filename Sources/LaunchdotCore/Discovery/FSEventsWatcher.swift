import CoreServices
import Foundation

final class FSEventsWatcher: @unchecked Sendable {
    typealias Handler = @Sendable ([ChangeEvent]) -> Void

    private final class CallbackBox {
        let handler: Handler

        init(handler: @escaping Handler) {
            self.handler = handler
        }
    }

    private let paths: [String]
    private let latency: TimeInterval
    private let box: CallbackBox
    private let queue = DispatchQueue(label: "launchdot.fsevents", qos: .utility)
    private var stream: FSEventStreamRef?

    init(paths: [String], latency: TimeInterval, handler: @escaping Handler) {
        self.paths = paths
        self.latency = latency
        self.box = CallbackBox(handler: handler)
    }

    deinit {
        stop()
    }

    @discardableResult
    func start() -> Bool {
        guard stream == nil else { return true }
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(box).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, eventFlags, _ in
            guard let info else { return }
            let box = Unmanaged<CallbackBox>.fromOpaque(info).takeUnretainedValue()
            let changedPaths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
            let subtreeFlags = FSEventStreamEventFlags(
                kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped
            )
            var events: [ChangeEvent] = []
            events.reserveCapacity(count)
            for index in 0..<min(count, changedPaths.count) {
                let isDirectory = eventFlags[index] & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsDir) != 0
                let mustScanSubtree = eventFlags[index] & subtreeFlags != 0
                events.append(ChangeEvent(path: changedPaths[index], isDirectory: isDirectory, mustScanSubtree: mustScanSubtree))
            }
            box.handler(events)
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)
        guard let created = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            latency,
            flags
        ) else { return false }
        FSEventStreamSetDispatchQueue(created, queue)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return false
        }
        stream = created
        return true
    }

    func stop() {
        guard let running = stream else { return }
        FSEventStreamStop(running)
        FSEventStreamInvalidate(running)
        FSEventStreamRelease(running)
        stream = nil
    }
}
