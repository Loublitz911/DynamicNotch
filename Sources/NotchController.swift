import AppKit
import Combine
import ServiceManagement
import SwiftUI

final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        isFloatingPanel = true
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        // nach isFloatingPanel setzen, sonst wird die Ebene zurückgesetzt
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
    }

    // Nicht unter die Menüleiste schieben lassen
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class NotchController: NSObject {
    let model = NotchModel()
    let media = NowPlayingController()
    let weather = WeatherModel()
    let battery = BatteryMonitor()
    let devices = DeviceBatteryMonitor()
    let calendar = CalendarModel()
    let system = SystemMonitor()
    let power = WattMeterClient()
    let runner = CommandRunner()
    let store = WidgetStore()
    let shelf = ShelfStore()
    private lazy var editor = EditorWindowController(
        store: store, weather: weather,
        wrap: { [unowned self] view in
            AnyView(view
                .environmentObject(self.model)
                .environmentObject(self.media)
                .environmentObject(self.weather)
                .environmentObject(self.battery)
                .environmentObject(self.devices)
                .environmentObject(self.calendar)
                .environmentObject(self.system)
                .environmentObject(self.power)
                .environmentObject(self.runner)
                .environmentObject(self.store))
        },
        tick: { [weak self] in self?.refreshWidgets() })

    private let panel = NotchPanel()
    private var monitors: [Any] = []
    private var cancellables = Set<AnyCancellable>()
    private var closeWork: DispatchWorkItem?
    private var openWork: DispatchWorkItem?
    private var pollTimer: Timer?
    private var dragChangeCount = NSPasteboard(name: .drag).changeCount
    private var fileDragActive = false
    private var dragWatchTimer: Timer?

    private var centerX: CGFloat = 0
    private var topY: CGFloat = 0

    private var defaults: UserDefaults { .standard }

    func start() {
        let root = NotchRootView()
            .environmentObject(model)
            .environmentObject(media)
            .environmentObject(weather)
            .environmentObject(battery)
            .environmentObject(devices)
            .environmentObject(calendar)
            .environmentObject(system)
            .environmentObject(power)
            .environmentObject(runner)
            .environmentObject(store)
            .environmentObject(shelf)
        let hosting = FirstMouseHostingView(rootView: root)
        hosting.sizingOptions = []
        panel.contentView = hosting

        model.requestOpen = { [weak self] in self?.open() }
        model.showMenu = { [weak self] in self?.showMenu() }
        model.showEditor = { [weak self] in self?.showEditor() }

        layout()
        panel.orderFrontRegardless()
        installMonitors()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)

        // Live-Aktivität, sobald etwas läuft
        Publishers.CombineLatest3(media.$current, media.$podcast, store.$items)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.updateActivity() } }
            .store(in: &cancellables)

        // Breite des Notch an die gewählten Widgets anpassen
        store.$items.sink { [weak self] _ in
            DispatchQueue.main.async { self?.widgetsChanged() }
        }.store(in: &cancellables)

        media.start()
        // Widgets erst nach dem Anzeigen laden, damit der Start nicht blockiert
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.refreshWidgets() }


        // Nur zum Testen: NOTCH_DEBUG_OPEN=home|shelf hält den Notch geöffnet
        if let tab = ProcessInfo.processInfo.environment["NOTCH_DEBUG_OPEN"] {
            debugKeepOpen = true
            model.tab = tab == "shelf" ? .shelf : .home
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.open() }
        }
        if ProcessInfo.processInfo.environment["NOTCH_DEBUG_LOCATION"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.weather.requestLocation() }
        }
        if ProcessInfo.processInfo.environment["NOTCH_DEBUG_EDITOR"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.editor.show() }
        }
    }

    private var debugKeepOpen = false

    // MARK: - Position

    @objc private func screensChanged() { layout() }

    private func targetScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func layout() {
        guard let screen = targetScreen() else { return }
        let frame = screen.frame
        var notchW: CGFloat = 190
        var notchH: CGFloat = max(frame.maxY - screen.visibleFrame.maxY, 30)
        centerX = frame.midX
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notchW = frame.width - left.width - right.width
            notchH = screen.safeAreaInsets.top
            centerX = frame.minX + left.width + notchW / 2
        }
        topY = frame.maxY
        model.notchSize = CGSize(width: notchW, height: notchH)

        model.openBodyWidth = store.bodyWidth(notchWidth: notchW)
        let w = WidgetStore.maxBodyWidth + 28 + 120
        let h = model.openHeight + 60
        panel.setFrame(NSRect(x: centerX - w / 2, y: topY - h, width: w, height: h), display: true)
    }

    private func screenRect(width: CGFloat, height: CGFloat) -> NSRect {
        NSRect(x: centerX - width / 2, y: topY - height, width: width, height: height)
    }

    /// Bereich, in dem die Maus den Notch "berührt"
    private var activeRect: NSRect {
        let s = model.shapeSize
        switch model.state {
        case .closed:
            let extra: CGFloat = fileDragActive ? 120 : 16
            return screenRect(width: s.width + extra, height: s.height + (fileDragActive ? 40 : 4))
        case .hover:
            return screenRect(width: s.width + 30, height: s.height + 14)
        case .open:
            return screenRect(width: s.width + 10, height: s.height + 10)
        }
    }

    // MARK: - Maus

    private func installMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp, .rightMouseDown]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] e in self?.handle(e, local: false) }) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in
            self?.handle(e, local: true)
            return e
        }) {
            monitors.append(l)
        }
    }

    private func handle(_ event: NSEvent, local: Bool) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            dragChangeCount = NSPasteboard(name: .drag).changeCount
            if event.type == .leftMouseDown { startDragWatch() }
            if !local && model.isOpen && !activeRect.contains(NSEvent.mouseLocation) {
                close()
                return
            }
        case .leftMouseDragged:
            if !fileDragActive && !local {
                let pb = NSPasteboard(name: .drag)
                if pb.changeCount != dragChangeCount,
                   pb.types?.contains(.fileURL) == true {
                    fileDragActive = true
                }
            }
        case .leftMouseUp:
            if fileDragActive {
                fileDragActive = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.mouseMoved() }
            }
        default: break
        }
        mouseMoved()
    }

    /// Während eine Datei gezogen wird, liefert macOS keine Maus-Ereignisse an andere Apps.
    /// Deshalb wird, solange die Maustaste gedrückt ist, selbst nachgeschaut.
    private func startDragWatch() {
        dragWatchTimer?.invalidate()
        dragWatchTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            if NSEvent.pressedMouseButtons & 1 == 0 {
                t.invalidate()
                self.dragWatchTimer = nil
                if self.fileDragActive {
                    self.fileDragActive = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.mouseMoved() }
                }
                return
            }
            if !self.fileDragActive {
                let pb = NSPasteboard(name: .drag)
                if pb.changeCount != self.dragChangeCount,
                   pb.types?.contains(.fileURL) == true {
                    self.fileDragActive = true
                }
            }
            if self.fileDragActive { self.mouseMoved() }
        }
        RunLoop.main.add(dragWatchTimer!, forMode: .common)
    }

    private func mouseMoved() {
        let p = NSEvent.mouseLocation
        let inside = activeRect.contains(p)
        let buttonDown = NSEvent.pressedMouseButtons & 1 != 0

        switch model.state {
        case .closed:
            if inside {
                if fileDragActive {
                    model.tab = .shelf
                    open()
                } else {
                    setState(.hover)
                    if defaults.bool(forKey: Settings.openOnHover) { scheduleOpen() }
                }
            }
        case .hover:
            if !inside {
                openWork?.cancel()
                setState(.closed)
            }
        case .open:
            if inside || buttonDown {
                closeWork?.cancel()
                closeWork = nil
            } else if closeWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.closeWork = nil
                    if !self.activeRect.contains(NSEvent.mouseLocation) { self.close() }
                }
                closeWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
            }
        }
        panel.ignoresMouseEvents = !activeRect.contains(NSEvent.mouseLocation)
    }

    private func scheduleOpen() {
        openWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.model.state == .hover else { return }
            self.open()
        }
        openWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    // MARK: - Zustände

    func open() { setState(.open) }

    func close() {
        if debugKeepOpen { return }
        closeWork?.cancel()
        closeWork = nil
        setState(.closed)
    }

    private func setState(_ new: NotchModel.State) {
        let old = model.state
        guard old != new else { return }
        let animation: Animation = new == .open
            ? .spring(response: 0.42, dampingFraction: 0.78)
            : .spring(response: 0.36, dampingFraction: 0.9)
        withAnimation(animation) { model.state = new }

        if new == .hover && old == .closed && defaults.bool(forKey: Settings.haptics) {
            Haptics.tap()
        }
        if new == .open {
            refreshWidgets()
            startPollTimer()
        } else if old == .open {
            if new == .closed { model.tab = shelf.items.isEmpty ? .home : model.tab }
        }
        if new == .closed { stopPollTimer() } else { startPollTimer() }
        panel.ignoresMouseEvents = !activeRect.contains(NSEvent.mouseLocation)
    }

    /// Sicherheitsnetz, falls ein Mausereignis verloren geht (z. B. schnelles Wegziehen)
    private func startPollTimer() {
        guard pollTimer == nil else { return }
        var ticks = 0
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.mouseMoved()
            ticks += 1
            if ticks % 14 == 0, self.model.isOpen {
                if self.store.has(.system) { self.system.refresh() }
                if self.store.has(.battery) || self.store.has(.batteries) { self.battery.refresh() }
                if self.store.has(.batteries) { self.devices.refresh() }
                self.runner.refresh(self.store.items)
            }
        }
    }

    private func stopPollTimer() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    // MARK: - Live-Aktivitäten

    private func updateActivity() {
        let state = store.hasNowPlaying ? media.current : (store.hasPodcast ? media.podcast : nil)
        let show = defaults.bool(forKey: Settings.liveActivities) && state?.playing == true
        let new: NotchModel.Activity = show ? .media : .none
        guard new != model.activity else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { model.activity = new }
    }

    // MARK: - Menü

    private func showMenu() {
        let menu = NSMenu()
        func item(_ title: String, _ action: Selector, key: String = "", on: Bool? = nil) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.target = self
            if let on { i.state = on ? .on : .off }
            menu.addItem(i)
        }
        item("Notch anpassen …", #selector(showEditor), key: ",")
        menu.addItem(.separator())
        item("Beim Darüberfahren öffnen", #selector(toggleHover), on: defaults.bool(forKey: Settings.openOnHover))
        item("Live-Aktivitäten anzeigen", #selector(toggleLive), on: defaults.bool(forKey: Settings.liveActivities))
        item("Haptisches Feedback", #selector(toggleHaptics), on: defaults.bool(forKey: Settings.haptics))
        menu.addItem(.separator())
        item("Bei der Anmeldung öffnen", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        item("Dynamic Notch beenden", #selector(quit), key: "q")

        closeWork?.cancel()
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        mouseMoved()
    }

    @objc private func toggleHover() { defaults.set(!defaults.bool(forKey: Settings.openOnHover), forKey: Settings.openOnHover) }
    @objc private func toggleHaptics() { defaults.set(!defaults.bool(forKey: Settings.haptics), forKey: Settings.haptics) }
    @objc private func toggleLive() {
        defaults.set(!defaults.bool(forKey: Settings.liveActivities), forKey: Settings.liveActivities)
        updateActivity()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Anmeldeobjekt konnte nicht geändert werden"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func showEditor() {
        close()
        editor.show()
    }

    // MARK: - Widgets

    private func refreshWidgets() {
        if store.has(.weather) { weather.refresh() }
        if store.has(.battery) || store.has(.batteries) { battery.refresh() }
        if store.has(.batteries) { devices.refresh() }
        if store.has(.calendar) { calendar.refresh() }
        if store.has(.system) { system.refresh() }
        runner.refresh(store.items)
    }

    private func widgetsChanged() {
        let width = store.bodyWidth(notchWidth: model.notchSize.width)
        if width != model.openBodyWidth {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { model.openBodyWidth = width }
        }
        refreshWidgets()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
