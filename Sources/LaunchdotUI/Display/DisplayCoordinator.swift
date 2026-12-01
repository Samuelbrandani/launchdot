import AppKit

@MainActor
final class DisplayCoordinator {
    private let model: AppModel
    private let screens: any ScreenProviding
    private let windowEntries: () -> [WindowListEntry]
    private let onResolved: (ScreenDescriptor, DotPosition) -> Void

    private var descriptors: [ScreenDescriptor] = []
    private var dwell = DwellTracker(dwell: DwellTracker.mouseRestDuration)
    private var dwellTask: Task<Void, Never>?
    private var pointerDisplayUUID: String?
    private var focusedDisplayUUID: String?
    private var mouseMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var workspaceObservers: [NSObjectProtocol] = []

    init(
        model: AppModel,
        screens: any ScreenProviding,
        windowEntries: @escaping () -> [WindowListEntry] = SystemWindowList.entries,
        onResolved: @escaping (ScreenDescriptor, DotPosition) -> Void
    ) {
        self.model = model
        self.screens = screens
        self.windowEntries = windowEntries
        self.onResolved = onResolved
    }

    func start() {
        descriptors = screens.current()
        model.screens = descriptors
        applyFirstLaunchPlacement()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reresolve() }
        }
        installTriggers()
        reresolve()
    }

    func placementDidChange() {
        installTriggers()
        reresolve()
    }

    func reresolve() {
        descriptors = screens.current()
        model.screens = descriptors
        recordDisplayNames()
        let context = PlacementContext(pointerDisplayUUID: pointerDisplayUUID, focusedDisplayUUID: focusedDisplayUUID)
        guard let resolved = DisplayResolver.resolve(model.placement, screens: descriptors, context: context) else { return }
        let requestedName = resolved.requestedUUID.flatMap { model.knownDisplayNames[$0] }
        model.displayStatusMessage = DisplayStatus.message(for: resolved, requestedName: requestedName)
        let stored = model.preferences.value(for: DisplayPreferences.positions)
        onResolved(resolved.screen, stored[resolved.screen.uuid] ?? .default)
    }

    func persist(_ position: DotPosition, on displayUUID: String) {
        var stored = model.preferences.value(for: DisplayPreferences.positions)
        stored[displayUUID] = position
        model.preferences.set(stored, for: DisplayPreferences.positions)
    }

    private func applyFirstLaunchPlacement() {
        let initialized = model.preferences.value(for: DisplayPreferences.placementInitialized)
        if let placement = DisplayBootstrap.initialPlacement(initialized: initialized, screens: descriptors) {
            model.setPlacement(placement)
            model.preferences.set(true, for: DisplayPreferences.placementInitialized)
        }
    }

    private func recordDisplayNames() {
        var names = model.knownDisplayNames
        for screen in descriptors {
            names[screen.uuid] = screen.name
        }
        guard names != model.knownDisplayNames else { return }
        model.knownDisplayNames = names
        model.preferences.set(names, for: DisplayPreferences.displayNames)
    }

    private func installTriggers() {
        removeTriggers()
        switch model.placement.mode {
        case .mouse:
            pointerDisplayUUID = DisplayResolver.screen(containing: NSEvent.mouseLocation, in: descriptors)?.uuid
            mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
                MainActor.assumeIsolated { self?.pointerMoved() }
            }
        case .focusedWindow:
            refreshFocusedDisplay()
            let center = NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
                let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.refreshFocusedDisplay()
                        self?.reresolve()
                    }
                }
                workspaceObservers.append(observer)
            }
        case .specific, .main:
            break
        }
    }

    private func removeTriggers() {
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
        }
        mouseMonitor = nil
        dwellTask?.cancel()
        dwellTask = nil
        dwell = DwellTracker(dwell: DwellTracker.mouseRestDuration)
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()
    }

    private func pointerMoved() {
        guard let uuid = DisplayResolver.screen(containing: NSEvent.mouseLocation, in: descriptors)?.uuid else { return }
        guard dwell.observe(uuid, now: Date()) else { return }
        dwellTask?.cancel()
        dwellTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(DwellTracker.mouseRestDuration))
            guard !Task.isCancelled, let self else { return }
            guard let confirmed = self.dwell.confirmed(now: Date()) else { return }
            self.pointerDisplayUUID = confirmed
            self.reresolve()
        }
    }

    private func refreshFocusedDisplay() {
        guard
            let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
            pid != ProcessInfo.processInfo.processIdentifier,
            let windowFrame = FocusedWindowFinder.frame(entries: windowEntries(), frontmostPID: pid)
        else { return }
        let appKitFrame = CoordinateFlip.appKitRect(fromDisplayRect: windowFrame, primaryHeight: screens.primaryHeight)
        focusedDisplayUUID = DisplayResolver.screen(mostOverlapping: appKitFrame, in: descriptors)?.uuid ?? focusedDisplayUUID
    }
}
