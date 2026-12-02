import AppKit
import LaunchdotCore
import Observation
import QuartzCore

@MainActor
public final class DotPanelController {
    private let model: AppModel
    private let screens: any ScreenProviding
    private let reduceMotion: any ReduceMotionSource
    private let panel = DotPanel()
    private let rootView = DotRootView()
    private let overlay = IdentifyOverlay()
    private lazy var coordinator = DisplayCoordinator(model: model, screens: screens) { [weak self] screen, position in
        self?.didResolve(screen: screen, position: position)
    }

    private var currentScreen: ScreenDescriptor?
    private var position = DotPosition.default
    private var appliedPresentation = DotPresentation.rest
    private var windowPresentation = DotPresentation.rest
    private var lifetime = PanelLifetime()
    private var teardownTask: Task<Void, Never>?
    private var shrinkTask: Task<Void, Never>?
    private var outsideClickMonitor: Any?
    private var shadowClickMonitor: Any?
    private var occlusionObserver: NSObjectProtocol?
    private var dragStartScreenUUID: String?
    private var hasShown = false

    public convenience init(model: AppModel) {
        self.init(model: model, screens: SystemScreenProvider(), reduceMotion: WorkspaceReduceMotionSource(workspace: .shared))
    }

    init(model: AppModel, screens: any ScreenProviding, reduceMotion: any ReduceMotionSource) {
        self.model = model
        self.screens = screens
        self.reduceMotion = reduceMotion
    }

    public func show() {
        CATransaction.begin()
        CATransaction.setCompletionBlock { LaunchTrace.finish() }
        defer { CATransaction.commit() }
        guard !hasShown else {
            panel.orderFrontRegardless()
            return
        }
        hasShown = true
        installContent()
        installModelHooks()
        observeReduceMotion()
        observeOcclusion()
        coordinator.start()
        trackPresentation()
        panel.orderFrontRegardless()
    }

    public func hide() {
        panel.orderOut(nil)
    }

    public func setPresentation(_ presentation: DotPresentation) {
        model.presentation = presentation
    }

    private func installContent() {
        let hosting = FirstMouseHostingView(rootView: DotContentView(model: model))
        hosting.sizingOptions = []
        hosting.frame = rootView.bounds
        hosting.autoresizingMask = [.width, .height]
        rootView.addSubview(hosting)
        rootView.onPointerEntered = { [weak self] in self?.model.handle(.pointerEntered) }
        rootView.onPointerExited = { [weak self] in self?.model.handle(.pointerExited) }
        panel.contentView = rootView
        panel.onEscape = { [weak self] in self?.model.handle(.escapePressed) }
    }

    private func installModelHooks() {
        model.identifyDisplays = { [weak self] in
            guard let self else { return }
            self.overlay.show(for: self.model.screens)
        }
        model.onPlacementChange = { [weak self] _ in self?.coordinator.placementDidChange() }
        model.onDragChanged = { [weak self] in self?.dragChanged() }
        model.onDragEnded = { [weak self] in self?.dragEnded() }
    }

    private func observeReduceMotion() {
        model.reduceMotion = reduceMotion.isReduced
        reduceMotion.observe { [weak self] reduced in
            self?.model.reduceMotion = reduced
        }
    }

    private func observeOcclusion() {
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.model.isDotOnVisibleDisplay = self.panel.occlusionState.contains(.visible)
            }
        }
    }

    private func didResolve(screen: ScreenDescriptor, position: DotPosition) {
        currentScreen = screen
        self.position = position
        model.edge = position.edge
        placeFrame()
    }

    private func placeFrame() {
        guard let screen = currentScreen else { return }
        let frame = DotLayout.frame(presentation: windowPresentation, position: position, visibleFrame: screen.visibleFrame)
        panel.setFrame(frame, display: false)
        rootView.hoverRect = DotLayout.contentRect(presentation: windowPresentation, edge: position.edge, windowSize: frame.size)
    }

    private func trackPresentation() {
        withObservationTracking {
            _ = model.presentation
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.presentationDidChange()
                self?.trackPresentation()
            }
        }
    }

    private func presentationDidChange() {
        let new = model.presentation
        guard new != appliedPresentation else { return }
        let old = appliedPresentation
        let hoverTrace = old == .rest && new == .pill ? Signposts.begin(.hoverToPill) : nil
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            if let hoverTrace {
                Signposts.end(hoverTrace)
            }
        }
        defer { CATransaction.commit() }
        appliedPresentation = new
        shrinkTask?.cancel()
        panel.acceptsKey = new == .panel
        if new == .panel { panel.makeKey() }
        applyLifetime(lifetime.presentationChanged(to: new))
        updateOutsideClickMonitor()
        if DotLayout.isExpansion(from: old, to: new) {
            windowPresentation = new
            placeFrame()
        } else {
            shrinkTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(DotLayout.shrinkDelay))
                guard !Task.isCancelled, let self else { return }
                self.windowPresentation = new
                self.placeFrame()
            }
        }
        if old == .panel, panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    private func applyLifetime(_ action: PanelLifetimeAction) {
        switch action {
        case .none:
            break
        case .cancelTeardown:
            teardownTask?.cancel()
            model.isPanelMounted = lifetime.isMounted
        case .scheduleTeardown:
            teardownTask?.cancel()
            teardownTask = Task { [weak self] in
                try? await Task.sleep(for: PanelLifetime.teardownDelay)
                guard !Task.isCancelled, let self else { return }
                self.lifetime.teardownFired()
                self.model.isPanelMounted = self.lifetime.isMounted
            }
        }
    }

    private func updateOutsideClickMonitor() {
        if model.presentation == .panel {
            guard outsideClickMonitor == nil else { return }
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.handle(.panelDismissed) }
            }
            shadowClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                let location = event.locationInWindow
                let windowNumber = event.windowNumber
                let swallowed = MainActor.assumeIsolated {
                    self?.dismissIfShadowClick(at: location, windowNumber: windowNumber) ?? false
                }
                return swallowed ? nil : event
            }
        } else {
            if let monitor = outsideClickMonitor {
                NSEvent.removeMonitor(monitor)
                outsideClickMonitor = nil
            }
            if let monitor = shadowClickMonitor {
                NSEvent.removeMonitor(monitor)
                shadowClickMonitor = nil
            }
        }
    }

    private func dismissIfShadowClick(at location: CGPoint, windowNumber: Int) -> Bool {
        guard windowNumber == panel.windowNumber,
              DotLayout.isInShadowRoom(location, presentation: windowPresentation, edge: position.edge, windowSize: panel.frame.size) else {
            return false
        }
        model.handle(.panelDismissed)
        return true
    }

    private func dragChanged() {
        if !model.isDragging {
            model.handle(.dragBegan)
            dragStartScreenUUID = currentScreen?.uuid
        }
        guard model.isDragging else { return }
        let pointer = NSEvent.mouseLocation
        guard let target = DisplayResolver.screen(containing: pointer, in: model.screens) ?? currentScreen else { return }
        currentScreen = target
        position = DotLayout.position(forPointer: pointer, in: target.visibleFrame)
        model.edge = position.edge
        placeFrame()
    }

    private func dragEnded() {
        guard model.isDragging else { return }
        let pointerInside = currentScreen.map {
            DotLayout.contentFrame(presentation: windowPresentation, position: position, visibleFrame: $0.visibleFrame)
                .contains(NSEvent.mouseLocation)
        } ?? false
        model.handle(.dragEnded(pointerInside: pointerInside))
        guard let screen = currentScreen else { return }
        coordinator.persist(position, on: screen.uuid)
        let outcome = DisplayDropPolicy.outcome(placement: model.placement, droppedOn: screen.uuid, startedOn: dragStartScreenUUID)
        switch outcome {
        case .keep:
            if model.placement.mode == .main || model.placement.mode == .focusedWindow {
                coordinator.reresolve()
            }
        case .askToAdopt:
            confirmAdopting(screen)
        }
    }

    private func confirmAdopting(_ screen: ScreenDescriptor) {
        let alert = NSAlert()
        alert.messageText = "Use \(screen.name) for the dot?"
        alert.informativeText = "The dot stays on the display you choose. You can change this later in Settings."
        alert.addButton(withTitle: "Use \(screen.name)")
        alert.addButton(withTitle: "Keep current display")
        NSApplication.shared.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            model.setPlacement(.specific(displayUUID: screen.uuid))
        } else {
            coordinator.reresolve()
        }
    }
}
